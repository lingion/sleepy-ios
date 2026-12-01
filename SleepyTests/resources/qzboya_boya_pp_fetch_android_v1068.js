
(function(){
  try {
    // 入口是燕大 CAS (cer.ysu.edu.cn), 登录后回调落到 yjsxt.ysu.edu.cn —
    // 只在平台域放行, CAS 页上点导入给出明确提示而非 404 请求
    if (location.hostname.indexOf('yjsxt.ysu.edu.cn') < 0 && location.pathname.indexOf('/pp/') < 0) {
      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先完成统一身份认证登录并进入研究生平台后再点导入'}));
      return;
    }
    var hdrs = {'Protocol-Type': location.protocol.replace(/:/g, '')};
    try {
      var m = document.cookie.match(/(?:^|;\s*)token=([^;]+)/);
      var tk = m ? decodeURIComponent(m[1]) : '';
      if (!tk) {
        var raw = sessionStorage.getItem('ROOT:APPSTORE');
        if (raw) { var j = JSON.parse(raw); if (j && j.token) tk = j.token; }
      }
      if (tk) hdrs['token'] = tk;
    } catch(e) {}
    var get = function(url){
      return fetch(url, {credentials:'include', headers:hdrs}).then(function(r){
        if (r.status === 401) throw new Error('登录态已失效，请重新登录研究生平台后再点导入');
        if (!r.ok) throw new Error('接口请求失败 HTTP ' + r.status);
        return r.json();
      }).then(function(j){
        if (j && String(j.code) === '401') throw new Error('登录态已失效，请重新登录研究生平台后再点导入');
        if (!j || (j.code !== 200 && j.code !== '200')) {
          throw new Error((j && j.message) ? j.message : '接口返回异常');
        }
        return j.data;
      });
    };
    get('/api/login/currentUser')
    .then(function(u){ return (u && u.termName) ? String(u.termName) : ''; })
    .catch(function(e){
      if (String(e && e.message || '').indexOf('登录态已失效') >= 0) throw e;
      return '';
    })
    .then(function(termName){
      return get('/api/microForm/term').then(function(terms){
        if (!Array.isArray(terms)) throw new Error('学期列表结构异常');
        var selected = terms.filter(function(term){ return term && (termName ? term.termName === termName : String(term.currentTerm) === '是'); });
        if (selected.length > 1) throw new Error('学期选择存在冲突，请重新进入本学期课表');
        var cur = selected[0];
        if (!cur || !cur.termName) throw new Error('未找到当前学期，请确认已进入本学期课表页');
        return cur;
      });
    })
    .then(function(term){
      var T = term.termName;
      // Calendar endpoints are inclusive: an end date on Monday still uses that week.
      var rawWeekCount = String(term.weekEnd == null ? '' : term.weekEnd).trim();
      var maxWeek;
      if (rawWeekCount) {
        maxWeek = Number(rawWeekCount);
        if (!/^\d+$/.test(rawWeekCount) || !(maxWeek >= 1 && maxWeek <= 30)) throw new Error('学期周数格式异常');
      } else {
        var firstDay = new Date(String(term.termBeginTime || '').slice(0, 10) + 'T00:00:00Z').getTime();
        var lastDay = new Date(String(term.termEndTime || '').slice(0, 10) + 'T00:00:00Z').getTime();
        maxWeek = Math.floor((lastDay - firstDay) / (7 * 24 * 3600 * 1000)) + 1;
        if (!(maxWeek >= 1 && maxWeek <= 30)) throw new Error('未取得完整学期周数，请重新进入本学期课表');
      }
      var periodsP = get('/api/schedule/class/setting/current?yearTerm=' + encodeURIComponent(T))
      .then(function(cfg){
        var periods = [];
        try {
          var lc = (cfg && cfg.lessonConfig) || [];
          for (var i = 0; i < lc.length; i++) {
            var t = lc[i].lessonTime || [];
            periods.push({
              node: lc[i].lessonNumber || (i + 1),
              start: String(t[0] || '').slice(11, 16),
              end: String(t[1] || '').slice(11, 16)
            });
          }
          periods.sort(function(a, b){ return a.node - b.node; });
        } catch(e) { periods = []; }
        return periods;
      }).catch(function(e){
        if (String(e && e.message || '').indexOf('登录态已失效') >= 0) throw e;
        return [];
      });
      var weekReqs = [];
      for (var w = 1; w <= maxWeek; w++) {
        weekReqs.push(
          get('/api/schedule/table/byStudent?page=0&size=500&whichWeek=' + w +
              '&yearTerm=' + encodeURIComponent(T))
          .then(function(rows){
            if (!Array.isArray(rows)) throw new Error('逐周课表结构异常，请重试');
            return rows;
          })
        );
      }
      return Promise.all([Promise.all(weekReqs), periodsP]).then(function(rs){
        var rows = [];
        for (var k = 0; k < rs[0].length; k++) rows = rows.concat(rs[0][k]);
        if (!rows.length) throw new Error('课表为空：请先在研究生平台"我的课表"页确认本学期已有课程');
        window.__sleepyBridge.onWiseduResult(JSON.stringify({
          ok: true,
          data: JSON.stringify({term: T, rows: rows}),
          periods: rs[1],
          startDate: String(term.termBeginTime || '').slice(0, 10)
        }));
      });
    })
    .catch(function(e){
      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e && e.message || e)}));
    });
  } catch(err) {
    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));
  }
})();