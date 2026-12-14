#!/bin/zsh -f
# 삼성 USB 프린터용 macOS IPP USB 설정 도구. 배포 파일명은 v1.0과 호환됩니다.
set -eu
setopt pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

fail() { print -ru2 -- "$1"; exit 1; }
usage() {
  cat <<'HELP'
삼성 USB 프린터 설정 도구
  ./SL-C510-USB.command [--list | --status | --apply | --restore] [--queue 대기열]
  --list       등록된 삼성 USB 프린터와 설정 요약
  --status     대기열 상태까지 표시 (비대화식 기본값)
  --apply      선택한 프린터의 ippusbd 점유를 확인한 뒤 서비스 끄기
  --restore    선택한 프린터의 IPP USB 서비스 다시 허용
옵션 없이 터미널에서 열면 선택 메뉴가 나옵니다. 번호 대신 Enter를 누르면 종료합니다.
HELP
}

# CUPS는 USB 모델명 안의 공백 등을 %HH 형태로 저장합니다.
decode_uri_field() {
  local s="$1"
  [[ -n "$s" && "$s" != *[[:cntrl:]\\]* && "${s//\%[a-fA-F0-9][a-fA-F0-9]/}" != *%* ]] || return 1
  printf -v REPLY '%b' "${s//\%/\\x}"
  [[ "$REPLY" != *[[:cntrl:]/]* ]]
}

is_samsung() {
  local vendor='^samsung([ ]+electronics([ .,]+co[ .,]*ltd[.]?)?)?$'
  [[ "${1:l}" =~ $vendor ]]
}

# reply = (모델, 일련번호). 대기열 이름이나 현지화된 lpstat 문구를 분석하지 않습니다.
parse_device() {
  local uri="$1" pattern='^[Uu][Ss][Bb]://([^/]+)/([^?]+)[?](.+)$'
  local REPLY model query item serial='' serial_pattern='^[A-Za-z0-9][A-Za-z0-9._-]*$'
  local -a match
  [[ "$uri" =~ $pattern ]] || return 1
  model="$match[2]"
  query="$match[3]"
  decode_uri_field "$match[1]" && is_samsung "$REPLY" || return 1
  decode_uri_field "$model" || return 1
  model="$REPLY"
  for item in "${(@s:&:)query}"; do
    [[ "${item:l}" == serial=* ]] || continue
    [[ -z "$serial" ]] && decode_uri_field "${item#*=}" || return 1
    serial="$REPLY"
  done
  [[ "$serial" =~ $serial_pattern ]] || return 1
  reply=("$model" "$serial")
}

typeset -a queues models serials
read_queues() {
  local names name line
  local -a reply
  queues=() models=() serials=()
  names=$(lpstat -e) || fail '인쇄 대기열을 읽지 못했습니다. 프린트 센터를 확인하세요.'
  for name in "${(@f)names}"; do
    [[ -n "$name" && "$name" != -* && "$name" != *[[:cntrl:][:space:],/#]* ]] || continue
    line=$(lpstat -v "$name" 2>/dev/null) || continue
    [[ "$line" != *$'\n'* ]] && parse_device "${line##* }" || continue
    queues+=("$name")
    models+=("$reply[1]")
    serials+=("$reply[2]")
  done
}

# 장치/인터페이스별로 묶어 다른 프린터의 USB 소유자를 잘못 읽지 않도록 합니다.
usb_owners() {
  {
    ioreg -r -c IOUSBHostDevice -d 1 -l -w 0 &&
    ioreg -r -c IOUSBHostInterface -d 1 -l -w 0
  } | awk -F'"' '
    function emit() {
      if (serial != "" && owner ~ /^pid [0-9]+, ippusbd$/) {
        split(owner, fields, /[ ,]+/)
        print serial, fields[2]
      }
    }
    /^\+-o / {emit(); serial = owner = ""}
    $2 == "USB Serial Number" || $2 == "kUSBSerialNumberString" {serial = $4}
    $2 == "UsbExclusiveOwner" {owner = $4}
    END {emit()}
  '
}

typeset -a active disabled owners
read_services() {
  local live off held
  # 서비스 이름은 macOS에서 가져옵니다. 제조사 표기와 모델명을 조합해 추측하지 않습니다.
  live=$(launchctl print system | awk '$3 ~ /^com\.apple\.print\.ippusb\./ {print substr($0,index($0,$3))}') ||
    fail '실행 중인 인쇄 서비스를 확인하지 못했습니다.'
  off=$(launchctl print-disabled system | awk -F'"' '$2 ~ /^com\.apple\.print\.ippusb\./ && $3 ~ /=> (disabled|true)/ {print $2}') ||
    fail '저장된 IPP USB 설정을 읽을 수 없습니다.'
  held=$(usb_owners) || fail 'USB 장치 정보를 읽을 수 없습니다.'
  active=("${(@f)live}")
  disabled=("${(@f)off}")
  owners=("${(@f)held}")
}

# CUPS에는 Samsung 접두사가 생략될 수 있습니다. 제품명과 일련번호를 모두 대조합니다.
find_service() {
  local model="${1:l}" serial="$2" label stem product vendor
  local -aU matches
  local prefix='com.apple.print.ippusb.'
  model="${model#samsung }"
  for label in "${active[@]}" "${disabled[@]}"; do
    [[ "$label" == "$prefix"*."$serial" && "$label" != *[[:cntrl:]/]* ]] || continue
    stem="${label#"$prefix"}"
    stem="${stem%."$serial"}"
    stem="${stem:l}"
    for product in "$model" "samsung $model"; do
      [[ "$stem" == *."$product" ]] || continue
      vendor="${stem%."$product"}"
      if is_samsung "$vendor"; then
        matches+=("$label")
        break
      fi
    done
  done
  target='' state=''
  if (( ${#matches} > 1 )); then
    state='서비스가 여러 개여서 구분할 수 없음'
  elif (( ${#matches} == 0 )); then
    state='일치하는 IPP USB 서비스 없음'
  else
    target="$matches[1]"
    if (( ${disabled[(Ie)$target]} )); then
      state='IPP USB 서비스 꺼짐'
    elif (( ${owners[(I)$serial *]} )); then
      state='ippusbd가 USB 점유 중'
    else
      state='ippusbd의 USB 점유가 확인되지 않음'
    fi
  fi
}

describe() {
  local i="$1" detail="$2"
  find_service "$models[i]" "$serials[i]"
  print -r -- "[$i] $models[i]  ·  $queues[i]  ·  $state"
  if [[ "$detail" == yes ]]; then
    lpstat -p "$queues[i]"
  fi
}

# 관리자 권한으로 실행하는 명령은 이 기기의 서비스 한 개로 한정합니다.
change_service() {
  /usr/bin/osascript - "$1" "system/$2" "$3" <<'APPLESCRIPT'
on run argv
  set service to quoted form of item 2 of argv
  set printerModel to item 3 of argv
  if item 1 of argv is "--apply" then
    set cmd to "set -e; /bin/launchctl disable " & service & "; if /bin/launchctl print " & service & " >/dev/null 2>&1; then /bin/launchctl bootout " & service & "; fi"
    set msg to printerModel & " 프린터의 macOS IPP USB 서비스만 끕니다."
  else if item 1 of argv is "--restore" then
    set cmd to "/bin/launchctl enable " & service
    set msg to printerModel & " 프린터의 macOS IPP USB 서비스를 다시 허용합니다."
  else
    error "잘못된 동작입니다."
  end if
  do shell script cmd with administrator privileges with prompt msg
end run
APPLESCRIPT
}

update_printer() {
  local action="$1" queue="$queues[$2]" model="$models[$2]" serial="$serials[$2]"
  local i jobs info pid label expected_owner
  # 메뉴를 열어 둔 동안 연결이나 대기열이 바뀌었을 수 있습니다.
  read_queues
  i=${queues[(Ie)$queue]}
  (( i )) && [[ "$models[i]" == "$model" && "$serials[i]" == "$serial" ]] ||
    fail '선택한 대기열이 변경되었습니다. 다시 실행하세요.'
  read_services
  find_service "$model" "$serial"
  [[ -n "$target" ]] || fail "$state. USB 연결과 모델을 확인하세요."
  label="$target"
  if [[ "$action" == --apply ]]; then
    if (( ${disabled[(Ie)$label]} && ! ${active[(Ie)$label]} )); then
      print '이미 IPP USB 서비스가 꺼져 있습니다.'
      return 0
    fi
    info=$(launchctl print "system/$label" 2>/dev/null) || fail '현재 프린터 서비스를 찾을 수 없습니다.'
    [[ "$(awk '$1=="program" && $2=="=" {print $3}' <<< "$info")" == /usr/libexec/ippusbd ]] ||
      fail '예상한 인쇄 서비스와 달라 중단했습니다.'
    pid=$(awk '$1=="pid" && $2=="=" {print $3}' <<< "$info")
    expected_owner="$serial $pid"
    [[ "$pid" == <1-> ]] && (( ${owners[(Ie)$expected_owner]} )) ||
      fail '이 프린터의 USB를 ippusbd가 점유한 상태가 아닙니다. 설정을 바꾸지 않았습니다.'
  elif (( ! ${disabled[(Ie)$label]} )); then
    print '이미 IPP USB 서비스가 허용되어 있습니다.'
    return 0
  fi
  for ((i=1; i<=${#queues}; i++)); do
    [[ "$serials[i]" == "$serial" ]] || continue
    jobs=$(lpstat -W not-completed -o "$queues[i]") || fail '인쇄 작업을 확인하지 못했습니다.'
    [[ -z "$jobs" ]] || fail "대기열 $queues[i]에 처리할 문서가 있어 변경하지 않았습니다."
  done
  change_service "$action" "$label" "$model" || fail '설정 변경이 완료되지 않았습니다. --status로 확인하세요.'
  read_services
  if [[ "$action" == --apply ]]; then
    (( ${disabled[(Ie)$label]} && ! ${active[(Ie)$label]} )) || fail '서비스 종료를 확인할 수 없습니다. --status로 확인하세요.'
    print 'IPP USB 서비스를 껐습니다. 프린트 센터에서 대기열을 확인하세요.'
  else
    (( ! ${disabled[(Ie)$label]} )) || fail 'IPP USB 설정 복구를 확인할 수 없습니다.'
    print '서비스를 다시 허용했습니다. 프린터 USB 케이블을 뺐다가 연결하세요.'
  fi
}

main() {
  local action='' queue='' choice='' i selected=0 target state detail=no
  while (( $# )); do
    case "$1" in
      --help|-h) usage; return ;;
      --queue)
        [[ -z "$queue" && -n "${2-}" && "$2" != -* ]] || fail '--queue 뒤에 대기열 이름 하나를 입력하세요.'
        queue="$2"; shift ;;
      --status|--list|--apply|--restore)
        [[ -z "$action" ]] || fail '실행할 동작을 하나만 선택하세요.'
        action="$1" ;;
      *) usage >&2; return 1 ;;
    esac
    shift
  done
  [[ -n "$action" || -t 0 ]] || action=--status
  read_queues
  (( ${#queues} )) || fail '일련번호가 있는 삼성 USB 대기열을 찾지 못했습니다. 프린터를 USB로 연결하고 삼성 드라이버로 등록하세요.'
  read_services
  if [[ -n "$queue" ]]; then
    selected=${queues[(Ie)$queue]}
    (( selected )) || fail '해당 삼성 USB 대기열을 찾지 못했습니다. --list로 확인하세요.'
  elif (( ${#queues} == 1 )); then
    selected=1
  fi
  if [[ "$action" == --status || "$action" == --list ]]; then
    [[ "$action" == --status ]] && detail=yes
    for ((i=1; i<=${#queues}; i++)); do
      (( ! selected || selected == i )) || continue
      describe "$i" "$detail"
    done
    return 0
  fi
  if (( ! selected )); then
    for ((i=1; i<=${#queues}; i++)); do describe "$i" no; done
    [[ -z "$action" ]] || fail '프린터가 여러 대입니다. --queue 대기열이름으로 하나를 지정하세요.'
    read -r 'choice?프린터 번호를 선택하세요 (Enter 종료) > ' || return 0
    [[ -n "$choice" ]] || return 0
    [[ "$choice" == <1-> && ${#choice} -le 6 ]] && (( choice <= ${#queues} )) || fail '목록에 있는 번호를 입력하세요.'
    selected="$choice"
  fi
  if [[ -z "$action" ]]; then
    describe "$selected" yes
    print '\n1. 삼성 드라이버가 USB를 직접 사용하도록 설정'
    print '2. macOS IPP USB 서비스 다시 허용'
    read -r 'choice?선택 (Enter 종료) > ' || return 0
    case "$choice" in
      1) action=--apply ;;
      2) action=--restore ;;
      *) return 0 ;;
    esac
  fi
  update_printer "$action" "$selected"
}
main "$@"
