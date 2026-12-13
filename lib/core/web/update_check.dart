// 새 판이 배포되면 열려 있던 탭이 스스로 다시 불러온다.
//
// 2026-12-13 사용자: «고친거 맞냐? 모바일 계속 떠있는데» — 폰에 열어 둔 탭은 앱 안 새로고침을 눌러도
// 데이터만 다시 읽고 앱 코드(main.dart.js)는 아침 것 그대로였다. build.sh 가 커밋 id 를
// APP_VERSION 으로 넣고 build/web/version.json 에도 적는다. 앱은 켤 때·화면으로 돌아올 때·5분마다
// version.json 을 보고, 다르면 페이지를 다시 불러온다.
export 'update_check_stub.dart' if (dart.library.js_interop) 'update_check_web.dart';
