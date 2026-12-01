// Exact Android v1.0.67 YETHAN_FETCH_JS (tag d0567a260).
// Android bridge spelling is preserved; the test harness supplies its transport.

(function(){
  try {
    if (location.hostname !== 'yhxt.swjtu.edu.cn') {
      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录西南交通大学逐专平台后再点导入'}));
      return;
    }
    // ytoken 取法（2026-10-08 诊断包实锤）：逐专平台的 JWT 只存在 **Cookie**，
    // localStorage 里根本没有（storage.json 全空；同刻平台自身请求带有效 JWT
    // 但无任何 JS 干预 → 只能是 Cookie 自动携带）。旧实现只读 localStorage，
    // 取到空串后误判"未登录"提前 return，课表请求从未发出。
    // 顺序：cookie → localStorage 兜底（兼容未来平台改存储方式）。
    // 若 ytoken 为 HttpOnly，两者都读不到 → 不发 ytoken 头，靠 credentials:'include'
    // 自动携带 Cookie（该路径已被平台自身请求证明可行）。因此**不因取不到 token 就
    // 提前 return**，而是照常发请求，用接口返回码判定登录态（比猜存储位置可靠）。
    var token = '';
    try {
      var cm = document.cookie.match(/(?:^|;\s*)ytoken=([^;]+)/);
      if (cm) token = decodeURIComponent(cm[1]);
    } catch(e) {}
    if (!token) {
      try { token = localStorage.getItem('ytoken') || ''; } catch(e) {}
    }
    // token 有值才发 ytoken 头；无值仅靠 Cookie，同样能通过鉴权
    var headers = {Accept:'application/json'};
    if (token) headers['ytoken'] = token;

    /** 登录页文案提示（仅在确认未登录时使用） */
    var loginHint = function() {
      var pageHint = '';
      try {
        var lower = (document.body ? document.body.innerText : '') || '';
        if (lower.indexOf('使用微信扫一扫登录') >= 0 || lower.indexOf('微信登录') >= 0) {
          pageHint = '当前停在微信扫码登录页：请用微信扫码并确认，或点「微信登录」旁的切换按钮改用账号密码登录，登录完成后再点导入';
        } else if (document.querySelector('input[type="password"]')) {
          pageHint = '当前停在账号密码登录页：请输入学号密码和验证码完成登录，登录完成后再点导入';
        }
      } catch(e2) {}
      return pageHint || '未取到登录凭据，请先登录逐专平台后再点导入';
    };

    var get = function(path) {
      return fetch(path, {method:'GET', credentials:'include', headers:headers}).then(function(r) {
        return r.text().then(function(txt) {
          if (!r.ok) throw new Error('HTTP ' + r.status);
          return txt;
        });
      });
    };
    Promise.all([
      get('/yethan/common/course-schedule/student-course-schedule'),
      get('/yethan/common-config')
    ]).then(function(values){
      var schedule = JSON.parse(values[0]);
      var config = JSON.parse(values[1]);
      if (!schedule || (schedule.code !== '00000' && schedule.code !== 0)) {
        var code = schedule && schedule.code ? String(schedule.code) : 'unknown';
        // 失效码 401/A0230/A0422 → 登录态过期；无 code → 多半是未登录（接口返回登录页）
        if (code === '401' || code === 'A0230' || code === 'A0422') {
          throw new Error('登录态已过期（' + code + '），请刷新重登后再点导入');
        }
        if (code === 'unknown') {
          throw new Error(loginHint());
        }
        throw new Error('课表接口返回 ' + code + '（登录态可能已过期，请刷新重登）');
      }
      // config 业务码回传（2026-10-08 实测：该平台失败用 HTTP 200 + 业务 401 包裹，
      // 只查 schedule.code 会静默放行 config 失败 → 节次时间静默缺失）。
      // config 失败不阻断导入（课表已到手），回传码供 Kotlin 端提示"手填节次"。
      var configCode = '';
      try { configCode = config && config.code != null ? String(config.code) : ''; } catch(e3) {}
      window.__sleepyBridge.onWiseduResult(JSON.stringify({
        ok:true,
        data:values[0],
        yethanConfig:config,
        yethanConfigCode:configCode
      }));
    }).catch(function(e){
      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));
    });
  } catch(err) {
    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));
  }
})();
