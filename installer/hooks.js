// Display Align — RS Installer 동기식 설치 훅
function beforeInstall(ctx) {
  if (ctx.operation === 'migrate' && ctx.migration) {
    log('이전 설치 전환: ' + ctx.migration.displayName + ' -> ' + ctx.app.version);
  } else {
    log(ctx.app.name + ' ' + ctx.app.version + ' (' + ctx.operation + ') 시작');
  }
}

function afterInstall(ctx) {
  log(ctx.app.name + ' 파일 준비 완료');
}

// 설치 완료 화면에 '시스템 실행시 자동으로 실행' 옵션 제공 (트레이 숨김 시작)
function startup(ctx) {
  return { executable: 'display_alignment.exe', args: ['--hidden'] };
}

function beforeUninstall(ctx) {
  log(ctx.app.name + ' 제거 시작');
}
