(function(){
  function fail(msg){ window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:msg})); }
  try {
    // ① 定位课表表单上下文: 顶层 document 未命中则遍历同源 iframe (§3.1-①)
    var pageUrl = location.href;
    function findScope(doc, docUrl){
      var texts = [[doc.documentElement.outerHTML, docUrl || location.href]];
      var frames = doc.querySelectorAll('iframe,frame');
      for (var i=0;i<frames.length;i++){
        try {
          var d = frames[i].contentDocument;
          if (d && d.documentElement && d.defaultView) texts.push([d.documentElement.outerHTML, d.defaultView.location.href]);
        } catch(e) {}
      }
      for (var j=0;j<texts.length;j++){
        var t = texts[j][0];
        var lower = t.toLowerCase();
        if (lower.indexOf('coursetableforstd') < 0 && lower.indexOf('coursetableform') < 0) continue;
        // 反串锚点 — 从 courseTableForStd 首次出现 (课表表单 action) 起切作用域:
        // 真实页干扰成绩表单的 addInput 排在其前, 而 semesterCalendar 排在
        // document.courseTableForm 绑定段之前 — action 锚点唯一两全 (§3.1-②)。
        var bind = lower.indexOf('coursetableforstd');
        if (bind < 0) bind = lower.indexOf('coursetableform');
        if (bind < 0) continue;
        var scope = t.substring(bind);
        if (/addInput\(\s*form\s*,\s*["']ids["']\s*,\s*["'](\d+)["']/.test(scope) ||
            /semesterCalendar\(\{[^}]*["']?\bvalue["']?\s*:\s*["'](\d+)["']/.test(scope) ||
            /<input\b(?=[^>]*\sname\s*=\s*["']ids["'])(?=[^>]*\svalue\s*=\s*["'](\d+)["'])[^>]*>/.test(scope) || /<input\b(?=[^>]*\sname\s*=\s*["']semester\.id["'])(?=[^>]*\svalue\s*=\s*["'](\d+)["'])[^>]*>/.test(scope)) {
          pageUrl = texts[j][1];
          return scope;
        }
      }
      return null;
    }
    var scope = findScope(document);
    var entryTried = false;
    var loginRe = /\/login(\?|$)|\/users\/sign_in/;
    // ①b 南开自动动线 (issue #236): 未登录 eamis 根返 148 字节桩页 (wusir96 2025-05 实测),
    //   登录成功也不自动落到课表页 → 停门户无 scope。仅 host 命中 eamis.nankai.edu.cn (含 webvpn
    //   hex 前缀形态) 时 GET 课表入口页取 scope 重试; 未登录被 302 踢回 /login → loginRe 报
    //   SESSION_EXPIRED。动线 = jxy18100 scrape_now.py (直接 navigate courseTableForStd.action)
    //   + zawnpn Dart 链 + liyue983 用户脚本直 GET 三源共识。NBCC 等其余校 host 不命中 → 行为不变。
    function tryEntryPage(done){
      if (scope || entryTried || !location.hostname.match(/eamis\.nankai\.edu\.cn/)) { done(); return; }
      entryTried = true;
      var entryUrl = new URL('courseTableForStd.action', pageUrl).href;
      fetch(entryUrl, {credentials:"same-origin", headers:{"X-Requested-With":"XMLHttpRequest"}}).then(function(r){
        if (loginRe.test(r.url)) { fail('登录态已失效,请在 WebView 内重新登录后再试'); return; }
        return r.text().then(function(t){
          var d = document.implementation.createHTMLDocument('');
          d.documentElement.innerHTML = t;
          scope = findScope(d, entryUrl);
          done();
        });
      }).catch(function(e){ done(); });
    }
    function run(){
    // ② 参数提取 (宽松 regex, §4; ids 取不到 → 不猜, 直接 err)
    function pick(re){ var m = scope.match(re); return m ? m[1] : null; }
    var ids = pick(/addInput\(\s*form\s*,\s*["']ids["']\s*,\s*["'](\d+)["']/)
           || pick(/<input\b(?=[^>]*\sname\s*=\s*["']ids["'])(?=[^>]*\svalue\s*=\s*["'](\d+)["'])[^>]*>/);
    if (!ids) { fail('未能从课表页提取学号参数, 请在课表页停留后重试'); return; }
    var semCal = pick(/semesterCalendar\(\{[^}]*["']?\bvalue["']?\s*:\s*["'](\d+)["']/)
              || pick(/<input\b(?=[^>]*\sname\s*=\s*["']semester\.id["'])(?=[^>]*\svalue\s*=\s*["'](\d+)["'])[^>]*>/);
    var semHidden = pick(/<input\b(?=[^>]*\sname\s*=\s*["']semester\.id["'])(?=[^>]*\svalue\s*=\s*["'](\d+)["'])[^>]*>/);
    var projectId = pick(/<input\b(?=[^>]*\sname\s*=\s*["']project\.id["'])(?=[^>]*\svalue\s*=\s*["'](\d+)["'])[^>]*>/) || '1';
    // ③ 候选 ≤3 组, Dart buildCourseTableParamsCandidates 同序 (§3.1-③), 去重
    var semesters = [];
    if (semCal) semesters.push(semCal);
    if (semHidden && semHidden !== semCal) semesters.push(semHidden);
    if (semesters.length === 0) { fail('未能从课表页提取学期参数, 请在课表页停留后重试'); return; }
    var seen = {}; var cands = [];
    for (var s=0;s<semesters.length;s++){
      var a = 'ignoreHead=1&setting.kind=std&startWeek=&project.id=' + projectId + '&semester.id=' + semesters[s] + '&ids=' + ids;
      var b = 'ignoreHead=1&setting.kind=std&startWeek=&semester.id=' + semesters[s] + '&ids=' + ids;
      if (!seen[a]) { seen[a]=1; cands.push(a); }
      if (!seen[b]) { seen[b]=1; cands.push(b); }
    }
    cands = cands.slice(0,3);
    // ④ 依序 POST 相对 endpoint (表单所在文档目录解析, 门户 hex 前缀自动保留) + ⑤ 判据链
    var endpoint = new URL('courseTableForStd!courseTable.action', pageUrl).href;
    function next(i){
      if (i >= cands.length) { fail('教务页未返回课表数据,请在课表页停留后重试'); return; }
      fetch(endpoint, {
        method:"POST",
        credentials:"same-origin",
        headers:{"Content-Type":"application/x-www-form-urlencoded; charset=UTF-8","X-Requested-With":"XMLHttpRequest"},
        body:cands[i]
      }).then(function(r){
        return r.text().then(function(t){ return {url:r.url, text:t}; });
      }).then(function(res){
        if (loginRe.test(res.url)) { fail('登录态已失效,请在 WebView 内重新登录后再试'); return; }
        if (res.text.indexOf("new TaskActivity(") >= 0) {
          window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:res.text, periods:[]}));
          return;
        }
        next(i+1);
      }).catch(function(e){ fail(String(e)); });
    }
    next(0);
    }
    if (scope) run();
    else tryEntryPage(function(){
      if (!scope) { fail('请先在门户进入 教务管理→我的课表 页面后再点导入'); return; }
      run();
    });
  } catch(err) {
    fail(String(err));
  }
})();
