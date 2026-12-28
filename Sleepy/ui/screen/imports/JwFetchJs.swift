// JwFetchJs.swift — ← JwWebViewLoginScreen.kt v1.0.60 (NUIT/KUST/NEU/YETHAN/CHAOXING/WHUT/EAMS5/EAMS5_AHU/BJTU)
// 教务 WebView 内 fetch 课表 JSON 脚本集合(8 个学校协议, 逐行移植自 v1.0.60)。
// 桥回调统一改 WKScriptMessage postMessage(window.webkit.messageHandlers.__sleepyBridge)。
// 派发入口见 JwWebViewLoginScreen.capture()。

import Foundation

// MARK: - NUIT_FETCH_JS(← JwWebViewLoginScreen.kt NUIT_FETCH_JS 原文移植)
//
// 南开大学 (jwapp 体系) 课表 JSON: currentUser 取学期 → student/courses 拉 JSON。
enum NuitFetchJs {
    static let js = """
    (function(){
      fetch('/jwapp/sys/homeapp/api/home/currentUser.do',{credentials:'include'})
        .then(function(r){return r.json();})
        .then(function(u){
          var term=u&&u.datas&&u.datas.welcomeInfo&&u.datas.welcomeInfo.xnxqdm;
          if(!term) throw new Error('无法识别当前学期');
          return fetch('/jwapp/sys/homeapp/api/home/student/courses.do?termCode='+encodeURIComponent(term),{credentials:'include'});
        })
        .then(function(r){return r.text();})
        .then(function(data){window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:true,data:data})});})
        .catch(function(e){window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:false,err:String(e)})});});
    })();
    """
}

// MARK: - KUST_FETCH_JS(← JwWebViewLoginScreen.kt KUST_FETCH_JS 原文移植)
//
// 昆明理工大学: queryAllTerm 取学期 → queryAWeekSchedule 拉 JSON(列表形态, 见 JwKustParser)。
enum KustFetchJs {
    static let js = """
    (function(){
      fetch('/api/uppcard/kbsz/queryAllTerm',{credentials:'include'})
        .then(function(r){return r.json();})
        .then(function(terms){
          var list=terms&&terms.data||[]; var term=list[0]&&list[0].XNXQ;
          if(!term) throw new Error('无法识别昆明理工学期');
          return fetch('/api/uppcard/kbsz/queryAWeekSchedule?XNXQ='+encodeURIComponent(term),{credentials:'include'});
        })
        .then(function(r){return r.text();})
        .then(function(data){window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:true,data:data})});})
        .catch(function(e){window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:false,err:String(e)})});});
    })();
    """
}

// MARK: - NEU_FETCH_JS(← JwWebViewLoginScreen.kt NEU_FETCH_JS 原文移植)
//
// 东北大学 (jwxt.neu.edu.cn) 金智新版教务的课表 JSON 抓取。
// 课表页面没有可供 HTML parser 使用的课程数据。登录态下依次取得当前学期、可用校区,
// 再向 getMyScheduleDetail.do 提交表单;返回的 datas.arrangedList 由 JwNeuParser 解析。
//
// 兼容北京航空航天大学新本研教务 (byxt.buaa.edu.cn, 2026-09-19 9 仓 cross-verified):
//   协议层同源(金智 jwapp homeapp family),但 BUAA 在 21/21 仓均 campusCode=""
//   直接 POST 不取校区端点(该端点 byxt 可能不暴露或返回非预期)。按 host 分流,
//   NEU 走完整三步(currentUser → campus → schedule),byxt 走两步
//   (currentUser → schedule, campusCode 留空)。
enum NeuFetchJs {
    static let js = """
    (function(){
      function finish(payload) {
        window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify(payload)});
      }

      function fetchJson(url, options) {
        var request = Object.assign({credentials:'include'}, options || {});
        return fetch(url, request).then(function(response) {
          return response.text().then(function(body) {
            if (!response.ok) throw new Error('请求失败 HTTP ' + response.status + ': ' + url);
            try {
              return JSON.parse(body);
            } catch (e) {
              throw new Error('接口返回不是 JSON: ' + url);
            }
          });
        });
      }

      // 兼容 NEU + byxt.buaa.edu.cn 同协议族 (金智 jwapp homeapp)
      var NEU_HOSTS = ['jwxt.neu.edu.cn', 'byxt.buaa.edu.cn'];

      try {
        var hostname = (location.hostname || '').toLowerCase();
        var isSupportedHost = NEU_HOSTS.indexOf(hostname) >= 0;
        if (!isSupportedHost) {
          finish({ok:false, err:'请先完成登录并进入教务系统 (东北大学 / 北京航空航天大学新本研) 后再点导入'});
          return;
        }

        // BUAA byxt.buaa.edu.cn: campusCode='' 直接 POST, 不取 getMyScheduledCampus
        //   9 仓实锤 (fontlos/buaa-api + BUAASubnet/UBAA + CoolwindHF/buaa2wakeup +
        //   cantBeFoundGroup/OpenBUAA + el-ev/BUAA-ics-gen + Krignd/KAgenda +
        //   Yiki21/iclass_buaa_tui + Lidozs55/BUAAer + Alyssumira/BUAA-Schedule),
        //   该端点在 byxt 未公开/不返回有效 campus 列表。
        var isBuaaByxt = hostname === 'byxt.buaa.edu.cn';

        fetchJson('/jwapp/sys/homeapp/api/home/currentUser.do')
        .then(function(userData) {
          var termCode = userData && userData.datas && userData.datas.welcomeInfo &&
            userData.datas.welcomeInfo.xnxqdm;
          if (!termCode) throw new Error('当前用户信息中没有学期代码，请重新登录后重试');

          if (isBuaaByxt) {
            var bodyBuaa = 'termCode=' + encodeURIComponent(String(termCode)) +
              '&campusCode=&type=term';
            return fetchJson('/jwapp/sys/homeapp/api/home/student/getMyScheduleDetail.do', {
              method:'POST',
              headers:{
                'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8',
                'X-Requested-With':'XMLHttpRequest'
              },
              body:bodyBuaa
            });
          }

          return fetchJson(
            '/jwapp/sys/homeapp/api/home/student/getMyScheduledCampus.do?termCode=' +
            encodeURIComponent(String(termCode))
          ).then(function(campusData) {
            var campuses = campusData && campusData.datas;
            var campusCode = Array.isArray(campuses) && campuses[0] && campuses[0].id;
            if (campusCode === undefined || campusCode === null || campusCode === '') {
              throw new Error('当前学期没有可用校区信息');
            }

            var body = 'termCode=' + encodeURIComponent(String(termCode)) +
              '&campusCode=' + encodeURIComponent(String(campusCode)) + '&type=term';
            return fetchJson('/jwapp/sys/homeapp/api/home/student/getMyScheduleDetail.do', {
              method:'POST',
              headers:{
                'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8',
                'X-Requested-With':'XMLHttpRequest'
              },
              body:body
            });
          });
        })
        .then(function(scheduleData) {
          var arranged = scheduleData && scheduleData.datas && scheduleData.datas.arrangedList;
          if (!Array.isArray(arranged)) throw new Error('课表响应中没有 arrangedList');
          finish({ok:true, data:JSON.stringify(scheduleData)});
        })
        .catch(function(error) {
          finish({ok:false, err:String(error && error.message ? error.message : error)});
        });
      } catch (error) {
        finish({ok:false, err:String(error && error.message ? error.message : error)});
      }
    })();
    """
}

// MARK: - YETHAN_FETCH_JS(← JwWebViewLoginScreen.kt YETHAN_FETCH_JS 原文移植)
//
// 西南交通大学逐专平台 (yhxt.swjtu.edu.cn): localStorage 'ytoken' 鉴权,
// 并发取 student-course-schedule + common-config 两个 JSON 接口。
// 区分微信扫码 / 账号密码登录页(不同错误文案, 2026-09-16 用户复测实锤)。
enum YethanFetchJs {
    // 与 Android v1.0.67 YETHAN_FETCH_JS 行为对齐：
    // 逐专平台 JWT 实际只在 Cookie，localStorage 不一定有值。取不到 token 不再阻断请求，
    // credentials:'include' 会自动携带 Cookie，用接口业务码判定登录态。
    static let js = """
    (function(){
      try {
        if (location.hostname !== 'yhxt.swjtu.edu.cn') {
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:false, err:'请先登录西南交通大学逐专平台后再点导入'})});
          return;
        }
        var token = '';
        try {
          var cm = document.cookie.match(/(?:^|;\\s*)ytoken=([^;]+)/);
          if (cm) token = decodeURIComponent(cm[1]);
        } catch(e) {}
        if (!token) {
          try { token = localStorage.getItem('ytoken') || ''; } catch(e) {}
        }
        var headers = {Accept:'application/json'};
        if (token) headers['ytoken'] = token;
        var loginHint = function() {
          var pageHint = '';
          try {
            var lower = (document.body ? document.body.innerText : '') || '';
            if (lower.indexOf('使用微信扫一扫登录') >= 0 || lower.indexOf('微信登录') >= 0) {
              pageHint = '当前停在微信扫码登录页：请用微信扫码并确认，或点「微信登录」旁的切换按钮改用账号密码登录，登录完成后再点导入';
            } else if (document.querySelector('input[type=\"password\"]')) {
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
            if (code === '401' || code === 'A0230' || code === 'A0422') {
              throw new Error('登录态已过期（' + code + '），请刷新重登后再点导入');
            }
            if (code === 'unknown') throw new Error(loginHint());
            throw new Error('课表接口返回 ' + code + '（登录态可能已过期，请刷新重登）');
          }
          var configCode = '';
          try { configCode = config && config.code != null ? String(config.code) : ''; } catch(e3) {}
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({
            ok:true,
            data:values[0],
            yethanConfig:config,
            yethanConfigCode:configCode
          })});
        }).catch(function(e){
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:false, err:String(e)})});
        });
      } catch(err) {
        window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:false, err:String(err)})});
      }
    })();
    """
}

enum JwYethanPeriods {
    // 西南交通大学官方通知《关于调整教学时间的通知》2025-2026 学年第一学期起执行的标准作息。
    // 接口没有 termLessonStr 时兜底，避免用户导入后还要手填十三节课时间。
    static let fallback: [(Int, String, String)] = [
        (1, "08:00", "08:45"), (2, "08:50", "09:35"), (3, "09:50", "10:35"),
        (4, "10:40", "11:25"), (5, "11:30", "12:15"), (6, "14:00", "14:45"),
        (7, "14:50", "15:35"), (8, "15:40", "16:25"), (9, "16:40", "17:25"),
        (10, "17:30", "18:15"), (11, "19:30", "20:15"), (12, "20:20", "21:05"),
        (13, "21:10", "21:55")
    ]

    static func from(config: [String: Any]?) -> (periods: [(Int, String, String)], startDate: String) {
        guard let data = config?["data"] as? [String: Any] else { return ([], "") }
        var periods: [(Int, String, String)] = []
        let lesson = (data["termLessonStr"] as? String) ?? ""
        if !lesson.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let slots: [(String, String)] = lesson.split(separator: ",").compactMap { segment -> (String, String)? in
                let parts = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                    .split(separator: "-")
                guard parts.count == 2 else { return nil }
                return (String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines),
                        String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            periods = slots.enumerated().map { (index, slot) in (index + 1, slot.0, slot.1) }
        }
        return (periods, (data["termStartDate"] as? String) ?? "")
    }
}

// MARK: - CHAOXING_FETCH_JS(← JwWebViewLoginScreen.kt v1.0.68 CHAOXING_FETCH_JS 逐行移植)
//
// 超星综合教务 (吉林工商 等 /admin 前缀部署): getMenuList 取学期 → queryKbForGrdb
// 个人课表; 404 HTML 回退 queryKbForXsd DOMParser 解析 + sdpkkbList (/pkgl/ 与 /xsd/ 两形态)。
// v1.0.68 重写对齐: loginHtml/session 守卫 (登录页 HTML、401/403 状态、业务 code 401/403、
// 同源 + redirect:'error' 闸), liveContext 多帧一致性 + xhid 正则放宽到 [A-Za-z0-9_-]{60,}
// (旧版 [A-Z0-9]{60,} 拒小写部署校), 采集结束 sameContext 复查, 可选元数据 4s 超时。
// 桥拼写字保持 iOS 形态, 其余与安卓运行时形态逐字一致 (回归测试以 .js 夹具互证)。
enum ChaoxingFetchJs {
    static let js = """
    (function(){
      var base = /^\\/admin(\\/|$)/.test(location.pathname) ? '/admin' : '';
      var initialUrl = location.href;
      function finish(payload) { window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify(payload)}); }
      function loginHtml(text) {
        return text.trim().startsWith('<') && (/<input\\b[^>]*type\\s*=\\s*["']?password/i.test(text) ||
          /casloginform|统一身份认证|会话已过期|session timeout/i.test(text));
      }
      function expired(error) { return !!(error && error.sessionExpired); }
      function sessionError() {
        var error = Error('登录态已失效，请重新登录后导入'); error.sessionExpired = true; return error;
      }
      async function get(path, allowMissing) {
        var target = new URL(path, location.href);
        if (target.origin !== location.origin) throw Error('教务请求必须保持同源');
        var response = await fetch(target.href, {method:'GET',credentials:'include',mode:'same-origin',
          redirect:'error',headers:{'X-Requested-With':'XMLHttpRequest'}});
        var text = await response.text();
        var finalUrl = response.url ? new URL(response.url, location.href) : target;
        if (finalUrl.origin !== location.origin || /\\/(?:login|cas|sso)(?:\\/|$)/i.test(finalUrl.pathname) ||
            loginHtml(text)) throw sessionError();
        // Staff-only endpoints answer a logged-in student with HTTP 400 "Student Access Denied".
        var denied = !response.ok && /student access denied/i.test(text);
        if (!denied && (response.status === 401 || response.status === 403)) throw sessionError();
        var missing = denied || response.status === 404;
        if (!response.ok && !(allowMissing && missing)) throw Error('教务请求失败 HTTP ' + response.status);
        return {text:text,missing:missing,denied:denied};
      }
      async function firstAvailable(paths, usable) {
        var result;
        for (var i = 0; i < paths.length; i++) {
          result = await get(base + paths[i],i < paths.length - 1);
          if (!result.missing && usable(result.text)) return result;
        }
        return result;
      }
      function json(result) {
        var value;
        try { value = JSON.parse(result.text); } catch(e) { throw Error('教务响应不是有效 JSON'); }
        if (value && (value.code === 401 || value.code === 403)) throw sessionError();
        if (value && value.success === false) throw Error('教务未返回课表数据');
        return value;
      }
      function selectedTerm(select, live) {
        if (!select) return '';
        if (live && select.value) return String(select.value);
        var options = Array.prototype.slice.call(select.options || []).filter(function(option){return !!option.value;});
        var explicit = options.filter(function(option){return option.hasAttribute('selected');});
        if (explicit.length === 1) return String(explicit[0].value);
        if (explicit.length > 1) throw Error('课表页存在多个已选学期');
        return options.length === 1 ? String(options[0].value) : '';
      }
      function context(doc, live, timetable) {
        function field(id) { var element = doc.querySelector(id); return element ? String(element.value || '') : ''; }
        var select = doc.querySelector('#xnxq1');
        // The portal home reuses #xhid for the account id, so read it only from a timetable page:
        // one known by its address, or one that has the semester control.
        return {xhid:timetable || select ? field('#xhid') : '',xqid:field('#xqdm'),xnxq:selectedTerm(select,live)};
      }
      function merge(primary, fallback) {
        return {xhid:primary.xhid || fallback.xhid || '',xqid:primary.xqid || fallback.xqid || '',
          xnxq:primary.xnxq || fallback.xnxq || ''};
      }
      function liveContext() {
        var sources = [{frame:null,doc:document,url:location.href}], values = {xhid:'',xqid:'',xnxq:''};
        var frames = document.querySelectorAll('iframe');
        for (var i = 0; i < frames.length; i++) {
          var frame, url;
          try {
            frame = frames[i].contentDocument;
            url = frames[i].contentWindow.location.href;
          } catch(e) { continue; /* Cross-origin frames cannot supply context. */ }
          // Both document and location must be readable, including inherited about:blank frames.
          if (frame) {
            sources.push({frame:frames[i],doc:frame,url:url});
          }
        }
        for (var j = 0; j < sources.length; j++) {
          var source = sources[j], body = source.doc.body && source.doc.body.innerHTML || '';
          var address = new URL(source.url,location.href);
          if (/\\/(?:login|cas|sso)(?:\\/|$)/i.test(address.pathname) || loginHtml(body)) throw sessionError();
          var current = context(source.doc,true,/\\/queryKbForXsd(?:\\/|$)/i.test(address.pathname));
          if (!current.xhid) current.xhid = address.searchParams.get('xhid') || '';
          if (!current.xhid && source.doc === document) {
            var found = body.match(/xhid['":\\s=]+['"]?([A-Za-z0-9_-]{60,})/);
            if (found) current.xhid = found[1];
          }
          for (var key of ['xhid','xqid','xnxq']) {
            if (values[key] && current[key] && values[key] !== current[key]) {
              throw Error('课表页面的学生、校区或学期信息不一致，请重新选择后导入');
            }
          }
          source.values = current;
          values = merge(values,current);
        }
        return {sources:sources,values:values};
      }
      function sameContext(before, after) {
        if (before.sources.length !== after.sources.length) return false;
        for (var i = 0; i < before.sources.length; i++) {
          var a = before.sources[i], b = after.sources[i];
          if (a.frame !== b.frame || a.doc !== b.doc || a.url !== b.url) return false;
          for (var key of ['xhid','xqid','xnxq']) if (a.values[key] !== b.values[key]) return false;
        }
        return true;
      }
      // These metadata requests are optional. A missing clock cannot discard already fetched courses.
      async function optional(action) {
        var timer;
        try { return await Promise.race([action(),new Promise(function(resolve){
          timer = setTimeout(function(){resolve(null);},4000);
        })]); } catch(error) { if (expired(error)) throw error; return null; }
        finally { if (timer !== undefined) clearTimeout(timer); }
      }
      (async function(){
        if (/\\/(?:login|cas|sso)(?:\\/|$)/i.test(location.pathname)) throw sessionError();
        var initialContext = liveContext(), live = initialContext.values;
        var menu = await optional(async function(){ return json(await get(base + '/api/getMenuList')); });
        var jsxq = menu && (menu.jsxq || menu.data && menu.data.jsxq) || {};
        var selected = merge(live,{xnxq:jsxq.dataXnxq,xqid:jsxq.xqid});
        var result = await get(base + '/pkgl/xskb/queryKbForGrdb?sf_request_type=ajax',true);
        var rows;
        if (result.missing || result.text.trim().startsWith('<')) {
          // Students denied by the staff endpoint go straight to the student ones.
          var roots = ['/pkgl/xskb','/xsd/pkgl/xskb'];
          if (result.denied) roots.reverse();
          if (!selected.xhid || !selected.xnxq) {
            var page = await firstAvailable(roots.map(function(root){return root + '/queryKbForXsd';}),
              function(text){return text.trim().startsWith('<');});
            if (!page.text.trim().startsWith('<')) throw Error('课表入口响应无效');
            var doc = new DOMParser().parseFromString(page.text,'text/html');
            selected = merge(live,merge(context(doc,false,true),selected));
          }
          if (!selected.xhid || !selected.xnxq) throw Error('请先打开我的课表并明确选择学期后导入');
          var params = '?xnxq=' + encodeURIComponent(selected.xnxq) + '&xhid=' + encodeURIComponent(selected.xhid) +
            '&xqdm=' + encodeURIComponent(selected.xqid) + '&zdzc=&zxzc=&xskbxslx=0';
          result = await firstAvailable(roots.map(function(root){return root + '/sdpkkbList' + params;}),
            function(text){return !text.trim().startsWith('<');});
        }
        var payload = json(result);
        rows = Array.isArray(payload) ? payload : payload && (payload.data || payload.rows);
        if (!Array.isArray(rows) || !rows.length) throw Error('课表为空或响应格式无效，请先打开我的课表后导入');
        var clock = await optional(async function(){
          return json(await get(base + '/api/getZclistByXnxq?xnxq=' + encodeURIComponent(selected.xnxq) +
            '&xqid=' + encodeURIComponent(selected.xqid) + '&role=&userId=&sf_request_type=ajax'));
        });
        var periods = [], clockRows = clock && clock.data && clock.data.jcsjszList;
        if (Array.isArray(clockRows)) {
          periods = clockRows.map(function(slot){
            return {node:Number(slot.jc),start:slot.kssj,end:slot.jssj};
          });
        }
        if (location.href !== initialUrl || !sameContext(initialContext,liveContext())) {
          throw Error('采集期间页面或学期已改变，请重新导入');
        }
        finish({ok:true,data:JSON.stringify({xnxq:selected.xnxq,dqzc:clock && clock.data && clock.data.dqzc || null,
          rows:rows,periods:periods}),periods:periods});
      })().catch(function(error){finish({ok:false,err:String(error.message || error)});});
    })();
    """
}
