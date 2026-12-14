#!/bin/zsh -f
# macOS에서 현재 Samsung C51x USB 대기열에 해당하는 IPP 서비스만 전환합니다.
set -eu
setopt pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

fail() { print -u2 -r -- "$1"; exit 1; }

queue=Samsung_C51x_Series
uri=$(lpstat -v "$queue" | sed -n 's|^.*\(usb://Samsung/C51x%20Series?serial=[A-Za-z0-9]*\)$|\1|p')
[[ -n "$uri" ]] || fail 'Samsung C51x Series USB 대기열을 찾지 못했습니다.'
serial=${uri##*=}
[[ -n "$serial" ]] || fail '프린터 일련번호를 확인할 수 없습니다.'
label="com.apple.print.ippusb.Samsung Electronics Co., Ltd..C51x Series.$serial"
target="system/$label"

show_status() {
  local services
  services=$(launchctl print-disabled system)
  if [[ "$services" == *"\"$label\" => disabled"* ]]; then
    print '이 프린터의 macOS IPP USB 서비스가 꺼져 있습니다. 삼성 드라이버가 USB를 직접 사용합니다.'
  else
    print '이 프린터의 macOS IPP USB 서비스가 허용돼 있습니다.'
  fi
  lpstat -p "$queue"
}

action=${1:---status}
if [[ $# -eq 0 && -t 0 ]]; then
  show_status
  print '\n1. 삼성 드라이버가 USB를 직접 사용하도록 설정'
  print '2. macOS IPP USB 서비스 다시 허용'
  print 'Enter 키를 누르면 변경 없이 종료합니다.'
  read -r 'choice?선택 > '
  case "$choice" in
    1) action=--apply ;;
    2) action=--restore ;;
    *) exit 0 ;;
  esac
fi

case "$action" in
  --status) show_status; exit 0 ;;
  --apply|--restore) ;;
  *) fail '사용 가능한 옵션은 --status, --apply, --restore입니다.' ;;
esac

jobs=$(lpstat -W not-completed -o "$queue")
[[ -z "$jobs" ]] || fail '대기 중인 문서가 있어 변경하지 않았습니다. 인쇄 작업이 끝난 후 다시 실행하세요.'
services=$(launchctl print-disabled system)
if [[ "$action" == --apply ]]; then
  if ! service_info=$(launchctl print "$target" 2>/dev/null); then
    if [[ "$services" == *"\"$label\" => disabled"* ]]; then
      show_status
      exit 0
    fi
    fail '해당 IPP USB 서비스를 찾지 못했습니다. 프린터 전원과 USB 연결을 확인하세요.'
  fi
  [[ "$service_info" == *'program = /usr/libexec/ippusbd'* ]] || fail '예상한 프린터 서비스와 달라 중단했습니다.'
elif [[ "$services" != *"\"$label\" => disabled"* ]]; then
  show_status
  exit 0
fi

/usr/bin/osascript - "$action" "$target" <<'APPLESCRIPT'
on run argv
  set service to quoted form of item 2 of argv
  if item 1 of argv is "--apply" then
    set cmd to "set -e; /bin/launchctl disable " & service & "; if /bin/launchctl print " & service & " >/dev/null 2>&1; then /bin/launchctl bootout " & service & "; fi"
    set msg to "이 SL-C510의 macOS IPP USB 서비스만 끕니다."
  else
    set cmd to "/bin/launchctl enable " & service
    set msg to "이 SL-C510의 macOS IPP USB 서비스를 다시 허용합니다."
  end if
  do shell script cmd with administrator privileges with prompt msg
end run
APPLESCRIPT

show_status
if [[ "$action" == --restore ]]; then
  print '서비스를 다시 시작하려면 프린터 USB 케이블을 뺐다가 연결하세요.'
fi
