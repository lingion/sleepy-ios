// JwStudIpFetchJs.swift — ← JwWebViewLoginScreen.kt 的 STUDIP_FETCH_JS 常量。
//
// Stud.IP：同源 fetch 自身 user id 再 fetch 课表 JSON，复用现成的桥回调（与
// NUIT/KUST 等纯 JSON API 学校共用，未新增桥接口）。
// 桥拼写按 iOS 形态改写：window.__sleepyBridge.onWiseduResult(JSON.stringify(x))
// → window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify(x)})，
// 其余逻辑（路径、字段、校验顺序、错误文案）与安卓原文逐字符一致。

import Foundation

enum StudIpFetchJs {
    static let js = """
(function(){
  function get(path) {
    return fetch('/api.php/' + path, {credentials:'include'}).then(function(response){
      if (!response.ok) throw new Error('STUDIP_HTTP_' + response.status);
      return response.json();
    });
  }
  function post(result) {
    window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify(result)});
  }
  function selectedSemester() {
    var chooser = document.querySelector('select[name="semester_id"]');
    return chooser ? chooser.value : new URLSearchParams(location.search).get('semester_id');
  }
  return Promise.resolve().then(function(){
    var term = selectedSemester();
    var validId = /^[a-f0-9]{32}$/;
    if (!validId.test(term)) throw new Error('请进入 Stud.IP 个人课表并选择学期');
    return get('user').then(function(user){
      var id = user && (user.user_id || user.id ||
        (user.attributes && (user.attributes.user_id || user.attributes.id)));
      if (!validId.test(id)) throw new Error('请先登录 Stud.IP');
      return Promise.all([get('semester/' + term), get('user/' + id + '/schedule/' + term)]);
    }).then(function(values){
      if (term !== selectedSemester()) throw new Error('所选学期已变化，请重新导入');
      var semester = values[0];
      var schedule = values[1];
      if (!semester || semester.id !== term || !Number.isSafeInteger(semester.seminars_begin) ||
          !Number.isSafeInteger(semester.seminars_end) || semester.seminars_begin <= 0 ||
          semester.seminars_end <= semester.seminars_begin) throw new Error('无法确认所选学期的授课日期');
      if (!schedule || typeof schedule !== 'object' || Object.keys(schedule).some(function(day){
        return !/^[0-6]$/.test(day);
      })) throw new Error('无法识别 Stud.IP 课表');
      return {sleepyStudIp:true, schedule:schedule, semesterBegin:semester.seminars_begin,
        semesterEnd:semester.seminars_end};
    });
  }).then(function(payload){
    post({ok:true, data:JSON.stringify(payload)});
  }, function(error){
    post({ok:false, err:String(error)});
  });
})();
"""
}
