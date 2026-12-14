# 삼성 SL-C510 맥 USB 인쇄 도구

윈도우에서는 잘 인쇄되는 **삼성 SL-C510**이 맥에서는 USB로 연결해도 오프라인으로 표시될 때 사용할 수 있는 도구입니다. macOS의 `ippusbd`가 USB 연결을 점유해 삼성 드라이버가 프린터에 접근하지 못하는 경우에만 사용하세요.

**[SL-C510-USB.zip 다운로드](https://github.com/yuyu04/sl-c510-macos-usb-fix/releases/latest/download/SL-C510-USB.zip)** · [릴리스 및 체크섬](https://github.com/yuyu04/sl-c510-macos-usb-fix/releases/latest) · [스크립트 내용 보기](https://github.com/yuyu04/sl-c510-macos-usb-fix/blob/main/SL-C510-USB.command) · [실제 해결 과정](https://blog.naver.com/yuyu04/224515256022)

## 사용 전 확인

삼성 드라이버를 설치한 뒤 USB로 프린터를 연결합니다. [삼성전자 SL-C510 지원 페이지](https://www.samsung.com/sec/support/model/SL-C510/)에서 드라이버를 받을 수 있습니다. 무선 연결이나 정상 작동하는 AirPrint 프린터에는 이 설정을 적용하지 마세요.

오프라인 증상이 나타날 때 터미널에서 다음 두 줄을 실행합니다.

```zsh
lpstat -v Samsung_C51x_Series
ioreg -r -n 'C51x Series' -l -w0 | grep UsbExclusiveOwner
```

- 첫 번째 결과에 `usb://Samsung/C51x%20Series?serial=`로 시작하는 주소가 있어야 합니다. 이 버전은 기본 대기열 이름 `Samsung_C51x_Series`를 사용합니다.
- 두 번째 결과의 `UsbExclusiveOwner`에 **`ippusbd`**가 표시되는 경우에만 아래 1번 메뉴를 사용하세요. 결과가 비어 있거나 다른 프로그램이 표시되면 원인이 다를 수 있습니다.
- 프린트 센터에서 인쇄 중이거나 대기 중인 문서가 없는지 확인하세요. 처리할 문서가 남아 있으면 도구는 변경을 중단합니다.

## 실행과 복구

1. ZIP을 풀고 `SL-C510-USB.command`를 열면 터미널에 상태와 메뉴가 표시됩니다. Enter만 누르면 설정을 바꾸지 않고 종료합니다.
2. **1번**을 선택하면 macOS가 관리자 승인을 요청합니다. 승인하면 이 프린터의 일련번호에 해당하는 IPP USB 서비스만 끕니다. 설정은 재부팅 후에도 유지되도록 저장됩니다.
3. 프린트 센터에서 대기열이 일시 정지돼 있다면 **재개**를 누르고 문서 한 장으로 시험해 보세요. 도구가 자동으로 문서를 인쇄하거나 대기열을 삭제하지 않습니다.
4. 원래대로 되돌리려면 같은 파일을 열어 **2번**을 선택하고 승인한 뒤, 프린터 USB 케이블을 뺐다가 다시 연결하세요. ZIP이나 스크립트를 삭제해도 설정은 유지됩니다.

이 파일은 서명되지 않은 셸 스크립트입니다. 실행하기 전에 내용을 읽어보세요. 터미널에서 직접 실행하려면 압축을 푼 폴더에서 아래 명령 중 하나를 사용하세요.

| 명령 | 동작 |
| --- | --- |
| `./SL-C510-USB.command --status` | 저장된 서비스 설정과 대기열 상태 확인 |
| `./SL-C510-USB.command --apply` | 해당 프린터의 IPP USB 서비스 비활성화 |
| `./SL-C510-USB.command --restore` | 해당 프린터의 IPP USB 서비스 다시 허용 |

## 동작 범위

스크립트는 맥에 등록된 USB 대기열에서 일련번호를 읽고 해당 기기의 `launchd` 서비스만 변경합니다. 드라이버 설치나 교체, 펌웨어 변경, 토너 경고 삭제, 외부 서버로의 일련번호 전송은 하지 않습니다. 대기열에 예전 오프라인 표시가 남아 있을 때의 확인 방법은 [해결 기록](https://blog.naver.com/yuyu04/224515256022)에 적었습니다.

Apple Silicon 맥의 macOS 27.2.1, 삼성 드라이버 3.93, SL-C510 유선 USB 환경에서 같은 설정을 적용한 뒤 A4 흑백 단면 인쇄를 확인했습니다. 컬러 인쇄와 재부팅 후 동작, 다른 기종은 확인하지 않았습니다. 이 도구는 개인이 만든 비공식 유틸리티입니다.

다른 모델에서 같은 현상을 분석한 [HP Laser 108a 사례](https://github.com/bkkflynnsta/hp10x-macos)를 참고했습니다. 문제를 공유할 때는 일련번호와 계정 이름을 가려 주세요.
