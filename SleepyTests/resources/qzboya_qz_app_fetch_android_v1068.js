
(function(){
  try {
    var post = function(obj){
      window.__sleepyBridge.onWiseduResult(JSON.stringify(obj));
    };
    var token = '';
    try { token = sessionStorage.getItem('Token') || ''; } catch(e) {}
    if (!token) {
      post({ok:false, err:'未取到登录令牌: 请先登录移动教务后再点导入'});
      return;
    }
    var getCfg = function(url){
      return fetch(url, {credentials:'include'})
        .then(function(r){
          if (!r.ok) { throw new Error('serverconfig.json HTTP ' + r.status); }
          return r.json();
        });
    };
    getCfg('serverconfig.json')
      .catch(function(){
        return getCfg('/dist/serverconfig.json');
      })
      .then(function(cfg){
        var apiUrl = String(cfg.ApiUrl || '').replace(/\/+$/,'');
        if (!apiUrl) { throw new Error('serverconfig.json 缺 ApiUrl'); }
        return apiUrl;
      })
      .then(function(apiUrl){
        var call = function(path){
          return fetch(apiUrl + path, {
            method:'POST',
            credentials:'include',
            headers: { 'token': token }
          }).then(function(r){
            if (r.status === 401) throw new Error('登录已过期: 请重新登录后再点导入');
            if (!r.ok) throw new Error('课表接口 HTTP ' + r.status);
            return r.text();
          }).then(function(text){
            var response = JSON.parse(text);
            if (response && String(response.code) === '401') throw new Error('登录已过期: 请重新登录后再点导入');
            if (!response || (String(response.code) !== '1' && String(response.code) !== '200')) {
              throw new Error('课表接口返回异常');
            }
            return response;
          });
        };
        // 课表端点一次只回一周 (week= 空 = 当前教学周, data 单元素);
        // 只抓当前周会丢掉仅在后续周出现的课 — 先取 teachingWeek 周数列表,
        // 再并行逐周拉取合并 (与燕大 boya_pp 逐周方案同构)
        return call('/teachingWeek').then(function(tw){
          if (!Array.isArray(tw.data) || !tw.data.length) throw new Error('未取得完整教学周列表，请进入本学期课表后重试');
          var weekNums = [];
          for (var i = 0; i < tw.data.length; i++) {
            var raw = String(tw.data[i] && tw.data[i].week).trim();
            var n = Number(raw);
            if (!/^\d+$/.test(String(raw)) || !(n >= 1 && n <= 30)) throw new Error('教学周列表格式异常');
            if (weekNums.indexOf(n) < 0) weekNums.push(n);
          }
          var reqs = weekNums.map(function(w){
            return call('/student/curriculum?week=' + w + '&kbjcmsid=')
              .then(function(response){
                if (!Array.isArray(response.data) || response.data.some(function(grid){
                  return !grid || !Array.isArray(grid.courses);
                })) throw new Error('第' + w + '周课表结构异常，请重试');
                return response;
              });
          });
          return Promise.all(reqs).then(function(weeks){
            post({ok:true, data: JSON.stringify({weeks: weeks})});
          });
        });
      })
      .catch(function(e){
        post({ok:false, err:String(e && e.message || e)});
      });
  } catch(err) {
    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));
  }
})()