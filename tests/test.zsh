#!/bin/zsh -f
# 로컬 큐, IOKit, launchd 및 관리자 호출을 모두 모의 처리합니다.
set -eu
source "${0:A:h:h}/SL-C510-USB.command" --help >/dev/null

typeset -A fake_queues
typeset -a fake_live fake_off
fake_busy=''
fake_program=/usr/libexec/ippusbd
fake_pid=492
fake_owner=492
fake_serial=TEST100
fake_count=0

lpstat() {
  case "$1" in
    -e) print -rl -- "${(@ok)fake_queues}" ;;
    -v)
      [[ -n "${fake_queues[$2]-}" ]] || return 1
      print -r -- "${2}에 대한 기기: $fake_queues[$2]" ;;
    -p) print -r -- "printer $2 is idle" ;;
    -W) if [[ "$4" == "$fake_busy" ]]; then print 'queued'; fi ;;
    *) return 1 ;;
  esac
}
ioreg() {
  [[ "$3" == IOUSBHostInterface ]] || return 0
  print -r -- '+-o Device@0  <class IOUSBHostInterface>'
  print -r -- "    \"USB Serial Number\" = \"$fake_serial\""
  print -r -- "    \"UsbExclusiveOwner\" = \"pid $fake_owner, ippusbd\""
  print -r -- '+-o Device@1  <class IOUSBHostInterface>'
  print -r -- '    "USB Serial Number" = "OTHER200"'
}
launchctl() {
  local service
  case "$1 $2" in
    'print system')
      for service in "${fake_live[@]}"; do print -r -- "  492    -    $service"; done ;;
    'print-disabled system')
      for service in "${fake_off[@]}"; do print -r -- "  \"$service\" => disabled"; done ;;
    'print system/'*)
      service="${2#system/}"
      (( ${fake_live[(Ie)$service]} )) || return 1
      print -r -- "    program = $fake_program"
      print -r -- "    pid = $fake_pid" ;;
    *) return 1 ;;
  esac
}
change_service() {
  print -r -- "MOCK $1 | $2 | $3"
  if [[ "$1" == --apply ]]; then
    fake_live=()
    fake_off+=("$2")
  else
    fake_off=()
  fi
}

# 각 호출은 별도 서브셸에서 실행되므로 모의 서비스 변경이 다음 테스트에 남지 않습니다.
check() {
  local expected="$1" fragment="$2" result rc=0
  shift 2
  result=$(main "$@" </dev/null 2>&1) || rc=$?
  if [[ "$rc" != "$expected" || "$result" != *"$fragment"* ||
        ( "$fragment" != MOCK* && "$result" == *MOCK* ) ]]; then
    print -ru2 -- "FAIL $* (expected $expected, $fragment) → $rc: $result"
    exit 1
  fi
  (( ++fake_count ))
}

prefix='com.apple.print.ippusb.'
first="${prefix}Samsung Electronics Co., Ltd..C51x Series.TEST100"
second="${prefix}Samsung.M2020 Series.ABC-456"
other="${prefix}Samsung Electronics Co., Ltd..C51x Series.OTHER200"
fake_queues=(
  IP 'ipp://example.invalid/printers/foo'
  Other 'usb://Other/C51x%20Series?serial=TEST100'
  Missing 'usb://Samsung/C51x%20Series'
  Blank 'usb://Samsung/C51x%20Series?serial='
  Bad 'usb://Samsung/Bad%0AName?serial=TEST100'
  Malformed 'usb://Samsung/Bad%2Name?serial=TEST100'
  Pseudo 'usb://SamsungOther/C51x%20Series?serial=TEST100'
  Invalid 'usb://Samsung/Bad%20Name?serial=A&serial=B'
)
fake_live=("$first")
fake_off=()
check 1 '일련번호가 있는 삼성 USB' --status
fake_queues[Studio_2]='usb://Samsung/C51x%20Series?serial=TEST100'
check 0 'C51x Series  ·  Studio_2  ·  ippusbd가 USB 점유 중' --list
check 0 'printer Studio_2 is idle'
check 0 "MOCK --apply | $first | C51x Series" --apply
check 0 '이미 IPP USB 서비스가 허용' --restore

fake_queues[Desk]='usb://SAMSUNG%20Electronics%20Co.%2C%20Ltd./M2020%20Series?interface=1&serial=ABC%2D456&other=0'
fake_live+=("$second")
check 1 '여러 대' --apply
check 1 '여러 대' --restore
check 0 'M2020 Series  ·  Desk' --queue Desk --status
check 1 '해당 삼성 USB 대기열' --queue Other --apply
check 1 '점유한 상태가 아닙니다' --queue Desk --apply
fake_serial=ABC-456
check 0 "MOCK --apply | $second | M2020 Series" --apply --queue Desk
fake_program=/other
check 1 '예상한 인쇄 서비스' --queue Desk --apply
fake_program=/usr/libexec/ippusbd
fake_pid=555
check 1 '점유한 상태가 아닙니다' --apply --queue Desk
fake_pid=492
fake_queues[Alias]="$fake_queues[Desk]"
fake_busy=Alias
check 1 '대기열 Alias' --apply --queue Desk
fake_busy=''
fake_live=("$first")
fake_off=("$second")
fake_serial=DISCONNECTED
check 0 '이미 IPP USB 서비스가 꺼져' --apply --queue Desk
check 0 "MOCK --restore | $second | M2020 Series" --restore --queue Desk
fake_busy=Desk
check 1 '대기열 Desk' --restore --queue Alias
fake_busy=''

fake_off=("$first")
fake_live=("$other")
fake_queues[Another]='usb://Samsung/C51x%20Series?serial=OTHER200'
check 0 "MOCK --restore | $first | C51x Series" --queue Studio_2 --restore
check 1 '점유한 상태가 아닙니다' --queue Another --apply
fake_off+=("${prefix}Samsung.C51x Series.TEST100")
check 1 '여러 개' --queue Studio_2 --restore
fake_off=("${prefix}Samsung.Other Model.TEST100")
check 1 '일치하는 IPP USB 서비스 없음' --queue Studio_2 --restore
fake_off=("${prefix}Samsung Electronics Co., Ltd..Samsung ML-2160 Series.TEST100")
fake_queues[Lab]='usb://Samsung/ML-2160%20Series?serial=TEST100'
check 0 "MOCK --restore | $fake_off[1] | ML-2160 Series" --restore --queue Lab
fake_live=("${prefix}Samsung Electronics Co., Ltd..SCX-3400 Series.TEST100")
fake_queues[Kitchen]='usb://Samsung/SCX-3400%20Series?serial=TEST100'
fake_serial=TEST100
check 0 "MOCK --apply | $fake_live[1] | SCX-3400 Series" --apply --queue Kitchen
fake_live=("${prefix}Samsung Electronics Co., Ltd..C43x Series.TEST100")
fake_queues[Color]='usb://Samsung/C43x%20Series?serial=TEST100'
check 0 "MOCK --apply | $fake_live[1] | C43x Series" --apply --queue Color
fake_owner=0
check 1 '점유한 상태가 아닙니다' --apply --queue Color
fake_owner=492
check 1 '하나만' --status --apply
check 1 '대기열 이름' --queue
print -r -- "OK · $fake_count tests"
