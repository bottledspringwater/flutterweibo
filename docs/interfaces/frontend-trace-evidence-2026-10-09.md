# 前端调用链源码证据

日期：2026-10-09。全部摘录来自官方公开 JavaScript；只解析源码，没有执行网站代码。行号为原始文件行号，列号显示为一基；offset 为 UTF-16 单元，结束位置不含末字符。完整 SHA-256、来源 URL 与精确范围见机器清单。

## E01

桌面请求插件、请求与响应拦截器 / install。[desktop-index-Xve1TSN5.js:775:324977](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `6222589..6225771`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n){axios.defaults.baseURL="",n.config.globalProperties.$http=axios,axios.interceptors.request.use(r=>Kr(this,null,function*(){var xe,st,ot;r.headers&&(r.headers["client-version"]=(xe=window==null?void 0:window.$VERSION)==null?void 0:xe.CLIENT,r.headers["server-version"]=(st=window==null?void 0:window.$VERSION)==null?void 0:st.SERVER);const o=r.params,c=r.data;o&&cleanRequest(o),c&&cleanRequest(c);const u=r.url||"",d={"/ajax/statuses/setLike":"weibo-like","/ajax/statuses/updateLike":"weibo-comment-like","/ajax/comments/create":"weibo-comment","/ajax/comments/reply":"weibo-comment-reply","/ajax/statuses/normal_repost":"weibo-comment-repost","/ajax/statuses/update":"weibo-post","/ajax/statuses/schedule/upload":"weibo-schedule-post"},R=Object.keys(d).find(at=>u.includes(at));if(R&&((ot=window.wbBotDetector)!=null&&ot.get))try{const at=yield window.wbBotDetector.get({useCache:!1,from:d[R]});at!=null&&at.rid&&(typeof r.data=="object"&&r.data!==null?r.data=or(Nn({},r.data),{fp:at.rid}):typeof r.data=="string"?r.data=`${r.data}&fp=${encodeURIComponent(at.rid)}`:r.data={fp:at.rid})}catch(at){}return r}),r=>Promise.reject(r)),axios.interceptors.response.use(r=>{var c;if((c=r==null?void 0:r.config)!=null&&c.disabledDefault)return r;const o=r.data;if(o){if(o.ok===-100&&o.url){const u=new URL(o.url);u.host==="weibo.com"&&u.pathname.match(/^\/newlogin/)?n.config.globalProperties.$Bus.$emit("loginPop"):window.location.href=o.url}if(o.ok===0)switch(o.error_type){case"alert":{o.btn||(o.btn={}),n.config.globalProperties.$Bus.$emit("dialog",{type:"alert",touchclose:!1,message:o.msg,btnConfirm:o.btn.text,title:o.btn.title,action:()=>{var u;(u=o.btn)!=null&&u.url&&(window.location.href=o.btn.url)}});break}case"confirm":{o.btn||(o.btn={}),n.config.globalProperties.$Bus.$emit("dialog",{type:"confirm",message:o.msg,btnConfirm:o.btn.text||"确定",btnCancel:o.btn.cancelText||"取消",title:o.btn.title,action:()=>{var u;(u=o.btn)!=null&&u.url&&(o.btn.target==="_blank"?window.open(o.btn.url):window.location.href=o.btn.url)}});break}case"toast":{if(o.skip_toast)break;n.config.globalProperties.$Bus.$emit("toast",{type:"warn",message:o.msg});break}case"link":{o.url&&(window.location.href=o.url);break}}}return r},r=>Kr(this,null,function*(){var c,u,d,R,xe,st,ot;if(r&&r.response&&((u=(c=r.response)==null?void 0:c.config)==null?void 0:u.method)==="post"){try{const ct=yield getValidateResult(r);if(ct)switch(ct.status){case"success":return r.response.config.data=mergePostData(r.response,ct.data,((R=(d=r==null?void 0:r.response)==null?void 0:d.data)==null?void 0:R.validate)||{}),axios.request(r.response.config);case"error":n.config.globalProperties.$Bus.$emit("wooToast",{type:"error",message:"验证失败，请稍后重试"});return;case"close":n.config.globalProperties.$Bus.$emit("wooToast",{type:"error",message:"取消验证"});return}}catch(ct){}const at=r.response.data;if(!((st=(xe=r.response)==null?void 0:xe.config)!=null&&st.ignore_toast)){const ct=at.msg||at.message||"获取数据失败";n.config.globalProperties.$Bus.$emit("toast",{type:"error",message:ct})}}const o=getCache((ot=r==null?void 0:r.response)==null?void 0:ot.config.url);return o?(o.skipCache=!0,Promise.resolve(o)):Promise.reject(r)}))}
```

## E02

移动请求插件、baseURL 与请求／响应拦截器。[mobile-app.e5a067e2.js:1:13564](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1)，offset `13563..17913`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/app.e5a067e2.js)。SHA-256：`10793102c5b394fae48a6a3ea96c4108cb213df349ef256724af87a6ef3b8655`。

```javascript
ction F(t){return t&&t.config&&"post"===t.config.method}function W(t){for(var e in t)0===t[e]||t[e]||delete t[e]}var N=Boolean("localhost"===window.location.hostname||"[::1]"===window.location.hostname||window.location.hostname.match(/^127(?:\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)){3}$/)),H=N?"development":"production";$.a.defaults.withCredentials=!0,$.a.defaults.headers.common["X-Requested-With"]="XMLHttpRequest",$.a.defaults.headers.common["MWeibo-Pwa"]="1",$.a.defaults.headers.post["Content-Type"]="application/x-www-form-urlencoded";var q=function(t){$.a.defaults.baseURL="".concat(window.location.protocol,"//m.weibo.cn"),"development"===H&&($.a.defaults.baseURL="https://m.weibo.cn"),/\.weibo.cn$/.test(window.location.hostname)&&($.a.defaults.baseURL="".concat(window.location.protocol,"//").concat(window.location.hostname)),t.prototype.$http=$.a,t.http=$.a,$.a.interceptors.request.use(function(){var t=Object(S["a"])(regeneratorRuntime.mark((function t(e){var n,o,r,i;return regeneratorRuntime.wrap((function(t){while(1)switch(t.prev=t.next){case 0:if(n=e.params,o=e.data,"get"===e.method&&(r=+("standalone"in window.navigator&&window.navigator.standalone)||"",n?(n.standalone=r,W(n)):r&&(e.params={standalone:r})),o)if(W(o),i="screen:".concat(window.screen.width,"x").concat(window.screen.height),o.append){try{"post"===e.method&&window.geetest_token&&Object.entries(window.geetest_token).forEach((function(t){var e=Object(j["a"])(t,2),n=e[0],r=e[1];o[n]=r}))}catch(a){console.log(a)}o.append("st",It.state.config.config.st),o.append("_spr",i)}else o.st=It.state.config.config.st,o._spr=i,e.data=U.a.stringify(o);return t.abrupt("return",e);case 5:case"end":return t.stop()}}),t)})));return function(e){return t.apply(this,arguments)}}(),(function(t){return Promise.reject(t)})),$.a.interceptors.response.use(function(){var t=Object(S["a"])(regeneratorRuntime.mark((function t(e){var n,o,r,i,a,s,c,l,u;return regeneratorRuntime.wrap((function(t){while(1)switch(t.prev=t.next){case 0:if(!F(e)||0!==e.data.ok||"captcha"!==e.data.error_type){t.next=20;break}if(t.prev=1,n=e.data.extra&&window.ValidateLoader&&window.ValidateLoader.handleCaptchaVerification,!n){t.next=14;break}return M["a"].$emit("mvToast",!1),o=window.ValidateLoader.handleCaptchaVerification,t.next=8,o("yidun",{captcha_id:e.data.extra,element:document.body});case 8:if(r=t.sent,"success"===r.status){t.next=11;break}return t.abrupt("return");case 11:i=U.a.parse(e.config.data),i=Object.assign({},i,r.data),e.config.data=i;case 14:return t.abrupt("return",$.a.request(e.config));case 17:t.prev=17,t.t0=t["catch"](1),console.warn("json parse error",t.t0);case 20:if(!(e.status>=400)){t.next=26;break}return a="",e.body&&e.body.msg?a=e.body.msg:(a="接口请求失败",e.status&&(a+="(".concat(e.status,")"))),M["a"].$emit("mvMsgbox",{type:"error",text:a}),window.Raven&&window.Raven.captureMessage("接口请求失败",{level:"warning",tags:{errorCode:e.status},extra:{msg:a}}),t.abrupt("return",e);case 26:if(s=e.data,!s){t.next=44;break}if(21301===s.error_code&&"production"!==H&&M["a"].$emit("mvMsgbox",{type:"alert",text:"TAuth2 Token 失效, 请联系老司机@王炜。"}),-100===s.ok&&s.url&&(c=new URL(s.url),"passport.weibo.cn"===c.host&&c.pathname.match(/^\/signin\//)?M["a"].$emit("login",c.searchParams.get("r")):window.location.href=s.url),0!==s.ok){t.next=44;break}M["a"].$emit("mvToast",!1),t.t1=s.error_type,t.next="alert"===t.t1?35:"confirm"===t.t1?37:"captcha"===t.t1?40:44;break;case 35:return M["a"].$emit("mvMsgbox",{type:"alert",text:s.msg}),t.abrupt("break",44);case 37:return s.btn||(s.btn={}),M["a"].$emit("mvMsgbox",{type:"confirm",title:s.title||"",text:s.msg,style:{color:s.btn.color||"orange"},btnText:s.btn.text||"",btnCallback:function(){s.btn.url&&(window.location.href=s.btn.url)}}),t.abrupt("break",44);case 40:return l=function(t){return t.length>0&&t.length<10},u="".concat($.a.defaults.baseURL,"/api/captcha/show?t=").concat(Date.now()),M["a"].$emit("mvMsgbox",{title:s.msg,type:"prompt",pic:u,validate:l},(function(t){if(t){M["a"].$emit("mvMsgbox",!1);var n=e.config,o=U.a.parse(n.data);o._code=t,n.data=o,$()(n)}})),t.abrupt("break",44);case 44:return t.abrupt("return",e);case 45:case"end":return t.stop()}}),t,null,[[1,17]])})));return function(e){return t.apply(this,arguments)}}(),(function(t){return Promise.reject(t)}))};r["a"].use(q);var B=null,V={data:{}},Y=new Map
```

## E03

桌面消息分类配置（顶层数组，不是函数）。[desktop-index-Xve1TSN5.js:670:353843](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670)，offset `4453792..4455269`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
tagMessage=[{name:"messageAll",value:"24小时全部",nextTag:[],api:"/ajax/message/msgList",parmas:{type:"all"},type:"list",isClick:!0,unread:"",unreadTag:""},{name:"atMe",value:"@我的微博",isClick:!1,unread:"",unreadTag:"mention_status",nextTag:[{name:"atWeibo",value:"@我的微博",api:"/ajax/statuses/mentions",parmas:{},type:"statuses",unread:"",unreadTag:"mention_status"},{name:"atWeibo",value:"关注人的微博",api:"/ajax/statuses/mentions",parmas:{filter_by_author:1},type:"statuses",unread:"",unreadTag:"attention_mention_status"},{name:"atWeibo",value:"原创微博",api:"/ajax/statuses/mentions",parmas:{filter_by_type:1},type:"statuses",unread:"",unreadTag:""},{name:"atCmt",value:"@我的评论",api:"/ajax/comments/mentions",parmas:{},type:"comments",unread:"",unreadTag:"all_mention_cmt"},{name:"atCmt",value:"关注人的评论",api:"/ajax/comments/mentions",parmas:{filter_by_author:1},type:"comments",unread:"",unreadTag:"attention_mention_cmt"}]},{name:"cmt",value:"收到的评论",isClick:!1,unread:"",unreadTag:"cmt",nextTag:[{name:"cmtInbox",value:"收到的评论",api:"/ajax/message/cmt",parmas:{},type:"comments",unread:"",unreadTag:"cmt"},{name:"cmtInbox",value:"关注人的评论",api:"/ajax/message/cmt",parmas:{filter_by_author:1},type:"comments",unread:"",unreadTag:"attention_cmt"},{name:"cmtOutbox",value:"发出的评论",api:"/ajax/message/myCmt",parmas:{},type:"comments",unread:"",unreadTag:""}]},{name:"likeInbox",value:"赞",nextTag:[],api:"/ajax/message/attitudes",parmas:{},type:"attitudes",isClick:!1,unread:"",unreadTag:"attitude"}]
```

## E04

桌面筛选消息加载器 / getSelectedTagInfo。[desktop-index-Xve1TSN5.js:670:357350](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670)，offset `4457299..4458122`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n){const{api:r,parmas:o,type:c}=n;this.abortController&&(this.abortController.abort(),this.abortController=null),this.abortController=new AbortController,this.$http({url:r,method:"get",params:or(Nn({},o),{max_id:this.mid}),signal:this.abortController.signal}).then(u=>{if(u&&u.data&&+u.data.ok==1){const d=u.data.data[c];if(this.messType=u.data.data.messType,d.length===0&&!this.mid){this.isLoading=!1,this.isEmpty=!0;return}this.mid=u.data.data.next_cursor?u.data.data.next_cursor:"",this.list=this.list.concat(d),this.isLoading=!0,(+this.mid==0&&c!=="list"||+this.nextId==0&&c==="list")&&(this.isLoading=!1,this.isRetry=!1)}else u.data.ok===0&&(this.isLoading=!1,this.isNoData=!1,this.isEmpty=!0,this.isRetry=!1)}).catch(u=>{u.message!=="canceled"&&(this.isLoading=!1,this.isNoData=!1,this.isEmpty=!0,this.isRetry=!1)})}
```

## E05

桌面普通消息加载器 / getNormalInfo。[desktop-index-Xve1TSN5.js:670:358187](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670)，offset `4458136..4459079`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n){const{api:r,parmas:o,type:c,name:u}=n;this.abortController&&(this.abortController.abort(),this.abortController=null),this.abortController=new AbortController,this.$http({url:r,method:"get",params:or(Nn({},JSON.parse(JSON.stringify(o))),{max_id:this.mid,sinceId:this.nextId}),signal:this.abortController.signal}).then(d=>{if(d.data.originOk===0)this.isLoading=!1,this.isNoData=!1,this.isEmpty=!0,this.isRetry=!1;else if(d&&d.data&&+d.data.ok==1){const R=d.data.data[c];if(R.length===0){this.isLoading=!1,this.isEmpty=!0;return}this.mid=d.data.data.next_cursor?d.data.data.next_cursor:"",this.nextId=d.data.data.nextId?d.data.data.nextId:"",this.list=this.list.concat(this.filterData(R,c,u)),this.isLoading=!0,(+this.mid==0&&c!=="list"||+this.nextId==0&&c==="list")&&(this.isLoading=!1,this.isRetry=!1)}else d.data.ok===0&&(this.isLoading=!1,this.isNoData=!1,this.isEmpty=!0,this.isRetry=!1)}).catch(()=>{this.isLoading=!1,this.isRetry=!1})}
```

## E06

移动消息分类配置 / data。[mobile-msg.202b4a2a.js:1:268](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1)，offset `267..590`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/msg.202b4a2a.js)。SHA-256：`224aee6da468edfadc0f15afa7bf7c337672ffc56772697d1e46e10b597eada1`。

```javascript
function(){return{tabGroup:{cmts:[{type:0,title:"评论",api:"message/cmt"},{type:1,title:"我发出的评论",api:"message/myCmt"}],atme:[{type:0,title:"微博",api:"message/mentionsAt"},{type:1,title:"评论",api:"message/mentionsCmt"}],like:[{type:0,title:"赞",api:"/message/attitude"}],notes:[{type:0,title:"未关注人私信",api:"/message/notelist"}]}}}
```

## E07

移动消息首页加载 / init。[mobile-msgsublist.fbf01261.js:1:3357](../../work/frontend_trace_2026-10-09/sources/mobile-msgsublist.fbf01261.js#L1)，offset `3356..3711`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/msgsublist.fbf01261.js)。SHA-256：`1fdb877ae26a8bea109b259963aa17935fc4f6b02244752ec1a236206b1fa4a6`。

```javascript
function(){var t=this;this.page=1;var e=this.tabs[this.tabIndex].api;this.$http.get(e,{params:{page:this.page}}).then((function(e){e.data.ok>0&&(t.setMsgList({items:e.data.data.data||e.data.data,tabIndex:t.tabIndex,page:t.page,path:t.$route.path,maxPage:e.data.data.maxPage||0}),t.$nextTick((function(){window.scroll(0,0),c["a"].$emit("mvLoadEnd")})))}))}
```

## E08

移动消息分页加载 / load。[mobile-msgsublist.fbf01261.js:1:3718](../../work/frontend_trace_2026-10-09/sources/mobile-msgsublist.fbf01261.js#L1)，offset `3717..4091`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/msgsublist.fbf01261.js)。SHA-256：`1fdb877ae26a8bea109b259963aa17935fc4f6b02244752ec1a236206b1fa4a6`。

```javascript
function(){var t=this;if(!this.loading&&!this.error){this.loading=!0;var e=this.tabs[this.tabIndex].api;this.$http.get(e,{params:{page:++this.page}}).then((function(e){if(t.loading=!1,e.data.ok>0){var a=e.data.data.data||e.data.data;a?t.updateMsgList({items:t.msgList.items.concat(a),page:t.page}):t.error=!0}else t.error=!0})).catch((function(){t.loading=!1,t.error=!0}))}}
```

## E09

桌面分组到信息流接口映射 / formatGroup。[desktop-index-Xve1TSN5.js:772:108528](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772)，offset `5846348..5846777`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n,r){let o="",c=[];return n!=null&&n.length&&n.forEach((u,d)=>{let R=25,xe=!1;r==="feed"?d===0&&u.gid.slice(0,5)==="10001"?(o="/ajax/feed/unreadfriendstimeline",n.title="全部关注",R=15,xe=!0):["11000","11001","11002"].includes(u.gid.slice(0,5))?o="/ajax/feed/friendstimeline":o="/ajax/feed/groupstimeline":r==="hot"&&(o="/ajax/feed/hottimeline");const st=or(Nn({},u),{name:u.title,api:o,count:R,loadEmptyPic:xe});c=c.concat(st)}),c}
```

## E10

桌面信息流参数与响应处理 / changeGroup。[desktop-index-Xve1TSN5.js:670:147666](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670)，offset `4247615..4250381`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n,r){const o=Object.assign({},n);if(this.search.visible&&o.name==="全部关注")return;+o.type==1?this.pagetype="homefeed":this.pagetype="groupfeed",this.cancel&&this.cancel();const c=this.$http.CancelToken;if(!o)return;o&&o.gid&&o.gid.slice(0,5)==="10001"?this.updateTitle("微博 – 随时随地发现新鲜事",null):this.updateTitle(`${o&&o.title} - 首页`,"%s - 微博"),o.gid&&["10001","11000"].includes(o.gid.slice(0,5))&&r!=="loadmore"&&(this.unread.status=0),this.setCurTab(o),r!=="loadmore"&&(this.list=[],this.max_id_str="",this.since_id=0,this.resetContentScroll()),this.isLoading=!0,this.isRetry=!1,this.isNoData=!1,this.isEmpty=!1;const u=o.api;let d={};o&&o.gid&&["10001","11000","11001","11002"].includes(o.gid.slice(0,5))?(d={list_id:o.gid,refresh:4,since_id:r!=="loadmore"?this.since_id:"",max_id:this.max_id_str,count:o.count||10},o.gid.slice(0,5)!=="10001"&&(d=or(Nn({},d),{fid:o.gid}))):d={list_id:o.gid,refresh:4,max_id:this.max_id_str,fast_refresh:1,count:o.count||10},this.emptyPic="",this.$http.get(u,{params:d,cancelToken:new c(R=>{this.cancel=R})}).then(R=>{if(R.skipCache&&this.list.length!==0){this.isLoading=!1,this.isRetry=!0;return}if(R.skipCache||setCache(u,R),this.since_id===0&&(this.showAdTip=R.data.skipAdTip),o.loadEmptyPic&&R.data.pc_empty_pic&&(o.emptyPic=R.data.pc_empty_pic),this.emptyPic=this.isDarkMode?getDarkUrl(o.emptyPic):o.emptyPic,this.isLoading=!1,this.$Bus.$emit("after-change-group"),R.data.statuses&&R.data.statuses.length){r!=="loadmore"&&(this.list=[]);const xe=R.data.statuses;for(const st of xe)st.mark&&st.promotion&&st.promotion.monitor_url&&st.promotion.monitor_url.length&&this.thirdMonitor(st.promotion.monitor_url,"show");this.list=this.mergeWeiboArray(this.list,xe),this.max_id_str=R.data.max_id_str,this.since_id=R.data.since_id,this.noCache=R.data.no_cache,this.isLoading=!0,r!=="loadmore"&&this.noCache!==1&&this.setLatestList({key:o.gid,value:R.data}),R.data.total_number===this.list.length&&(this.isLoading=!1,this.isNoData=!0),R.data.max_id||(this.isLoading=!1,this.isNoData=!0)}else if(R.data.statuses&&R.data.statuses.length===0&&R.data.no_cache!==1&&this.latestList[this.curTab.gid]&&this.latestList[this.curTab.gid].statuses&&this.latestList[this.curTab.gid].statuses.length){const xe=this.latestList[this.curTab.gid];this.list=xe.statuses,this.max_id_str=xe.max_id_str,this.since_id=xe.since_id,this.noCache=xe.no_cache,this.isLoading=!0}else(R.data.statuses&&R.data.statuses.length===0||R.data.total_number===0)&&(this.isEmpty=!0);if(o.gid.slice(0,5)==="10001"&&R.data.trendsList&&R.data.trendsList.length)for(const xe of R.data.trendsList)this.list.splice(xe.position,0,xe);this.$nextTick(()=>{this.isClick=!1})}).catch(R=>{this.list.length===0&&R.message!=="canceled"&&(this.isEmpty=!0),this.isLoading=!1,this.isRetry=!0})}
```

## E11

移动信息流／收藏导航配置 / getTabGroup。[mobile-main.b53719c4.js:1:33254](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1)，offset `33253..34476`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/main.b53719c4.js)。SHA-256：`9738440d1e159a9524d56ac63a5f9c9e80a3dea686bd59323013daefb6dae0e8`。

```javascript
function(){var t=this;return this.$http.get("api/config/list").then((function(e){if(e.data&&e.data.ok>0){var a=e.data.data,s=[],i=a.hot;if(i&&i.hotWord&&t.updateHotword(i.hotWord),a.groups&&a.groups.length){t.$store.dispatch("updateLoggedin",!0);var r=f(a.groups),c=[{type:0,name:"关注",gid:"all",api:"feed/friends",typeId:"max_id"},{type:1,name:"好友圈",gid:"circle",api:"feed/circle",typeId:"max_id"},{type:1,name:"悄悄关注",gid:"private",api:"feed/private",typeId:"max_id"},{type:1,name:"我赞过",api:"api/container/getIndex?containerid=230869".concat(t.config.uid,"_-_mix&openApp=0"),gid:"230869".concat(t.config.uid,"_-_mix"),url:"/p/index?containerid=230869".concat(t.config.uid,"_-_mix")},{type:1,name:"我的收藏",api:"api/container/getIndex?containerid=230259&openApp=0",gid:"230259",url:"/p/index?containerid=230259"}];s.push({children:c.concat(r),curGroupIndex:0})}else t.$store.dispatch("updateLoggedin",!1);if(+n["a"].getData("h5_mlogin")!==+t.mlogin&&(n["a"].setData("h5_mlogin",+t.mlogin),n["a"].removeData("h5_cur_group"),n["a"].removeData("h5_feed_data"),n["a"].removeData("h5_curscroll")),a.channel&&a.channel.length){var o=a.channel.map((function(t){return{children:[p(t)]}}));s=s.concat(o)}t.tabs=s,m=s,t.initCurTab()}}))}
```

## E12

移动通用列表首页加载 / init_first_data。[mobile-main.b53719c4.js:1:121482](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1)，offset `121481..122974`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/main.b53719c4.js)。SHA-256：`9738440d1e159a9524d56ac63a5f9c9e80a3dea686bd59323013daefb6dae0e8`。

```javascript
function(){var t=this;if(this.cur_group){var e=this.cur_group.api,a=e.indexOf("?")>0?e:"".concat(e,"?");if(!0!==this.is_request){this.is_request=!0;var s=this;this.$http.get(a,{timeout:3e4}).then((function(e){if(e.data&&e.data.ok){"all"===t.cur_group.gid&&t.freezeUnreadKey("status");var a=e.data.data;if(a.statuses=a.statuses||a.cards,a.statuses&&a.statuses.length>0)if(a.cards&&22===a.cards[0].card_type)s.no_data.flag=!0;else{var i=a.statuses;t.max_id=a.max_id,t.since_id=a.cardlistInfo?a.cardlistInfo.since_id:"",a.page?t.page=a.page:a.cardlistInfo&&(t.cardlistInfo=a.cardlistInfo,t.page=a.cardlistInfo.page,t.dbCards=[[],[]],t.handleDbFallsCards(a.cards)),a.trends&&a.trends[0]&&(i=a.trends[0]["feeds"]?a.trends[0]["feeds"].concat(i):a.trends.concat(i)),s.list_cur=i,s.$nextTick((function(){if(!t.isDbFalls){var e,a,r,c=s.$refs.cont.children;for(e=0;e<c.length;e++)a=c[e].offsetHeight,r=s.feed_id++,Object.assign(i[e],{hei:a,feed_id:r})}s.list_all=i;var n=document.documentElement.clientHeight||window.innerHeight,o=s.list_cur.length;s.since=s.list_cur[0].feed_id,s.max=s.list_cur[o-1].feed_id,s.first_scroll=.5*s.$refs.cont.offsetHeight-n/2,window.onscroll=s.scrolling})),s.no_data.flag=!1}else s.no_data.flag=!0}else s.net_error.flag=!0,s.net_error.msg=e.data.msg||s.net_error.msg;s.$nextTick((function(){s.is_request=!1,s.is_refresh=!1,o["a"].$emit("mvLoadEnd")}))})).catch((function(){s.is_request=!1,o["a"].$emit("mvLoadEnd"),s.net_error.flag=!0,s.net_error.msg="网络异常，稍后请刷新重试~"}))}}}
```

## E13

移动通用列表分页响应处理 / load_more。[mobile-main.b53719c4.js:1:123421](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1)，offset `123420..124205`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/main.b53719c4.js)。SHA-256：`9738440d1e159a9524d56ac63a5f9c9e80a3dea686bd59323013daefb6dae0e8`。

```javascript
function(t,e){var a=this;!0!==this.is_request&&(this.is_request=!0,this.re_do=!1,this.$http.get(t,{timeout:3e4}).then((function(t){if(!t.data||!t.data.ok)throw new Error({msg:t.data.msg});"all"===a.cur_group.gid&&a.freezeUnreadKey("status");var e=t.data.data;e.statuses=e.statuses||e.cards,e.statuses.length>0&&(e.cards&&22===e.cards[0].card_type?(a.is_request=!1,o["a"].$emit("mvLoadEnd")):(a.max_id=e.max_id,a.since_id=e.cardlistInfo?e.cardlistInfo.since_id:"",e.page?a.page=e.page:e.cardlistInfo&&(a.cardlistInfo=e.cardlistInfo,a.page=e.cardlistInfo.page,a.handleDbFallsCards(e.cards),a.isDbFalls&&a.$nextTick((function(){a.is_request=!1}))),a.save_height(e)))})).catch((function(t){e&&o["a"].$emit("mvToast",{type:"error",text:t.msg||"网络异常，请稍后再试~"}),a.is_request=!1,a.re_do=!0})))}
```

## E14

桌面正文请求 / getWB。[desktop-index-Xve1TSN5.js:775:112154](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `6009766..6010365`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){this.deleteWb={status:!1,text:""},this.$http.get(this.api,{params:{id:this.$route.params.id,locale:getLocalLang(),isGetLongText:!0}}).then(n=>{n.data&&n.data.ok?(this.data=n.data,this.data.id_raw=this.$route.params.id,this.curDetailWeiboData=this.data,this.handleActLog("visit"),this.afterGetData(),this.correctRouter()):(n.data.error_code===27004?(this.deleteWb.status=!0,this.deleteWb.qrcode=!0):n.data.error_code&&(this.deleteWb.status=!0),this.deleteWb.text=n.data.message)}).catch(n=>{const r=n.response.data;(r.errno||r.error_code)&&(this.deleteWb.status=!0,this.deleteWb.text=r.message)})}
```

## E15

桌面转发／评论／点赞列表 / getList。[desktop-index-Xve1TSN5.js:775:92483](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `5990095..5997636`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n,r,o){this.cancel&&this.cancel(),this.loadMoreManuel=!1;let c={},u="",d={};const R=this.$http.CancelToken,xe=this.list.length===0?10:this.count;if(this.weiboData.idstr)if(this.curTab==="repost")u="/ajax/statuses/repostTimeline",d={id:this.weiboData.idstr,page:this.page,moduleID:"feed",count:xe};else if(this.curTab==="comment")if(r==="reload"&&(this.curTabIndex=0,this.filterGroup=[]),r==="approvalComments"||r==="aiComments")u="/ajax/approval/list",d={id:this.weiboData.idstr,max_id:this.max_id,count:xe,filter_type:0,is_reload:1,scene:r==="aiComments"?"ai_assistant":"approval"};else{if(this.$route.params.commentTabParms)c=this.$route.params.commentTabParms;else if(this.filterGroup&&this.filterGroup.length&&this.curTabIndex>=0&&this.filterGroup[this.curTabIndex].param){const ot=this.filterGroup[this.curTabIndex].param,at=ot.split("=")[0],ct=ot.split("=")[1];c[at]=ct}u="/ajax/statuses/buildComments";const st=this.cid&&!this.isAnchorIdSent?{anchor_id:this.cid}:{};d=or(Nn(Nn({},c),st),{is_reload:1,id:this.weiboData.idstr,is_show_bulletin:this.weiboData.is_show_bulletin,is_mix:0,max_id:this.max_id,count:xe,uid:this.weiboData.user.id,fetch_level:0,locale:getLocalLang()}),st.anchor_id&&(this.isAnchorIdSent=!0)}else this.curTab==="attitude"&&(u="/ajax/statuses/likeShow",d={id:this.weiboData.idstr,attitude_type:0,attitude_enable:1,page:this.page,count:xe});this.isLoading=!0,this.isRetry=!1,u&&this.$http.get(u,{params:d,cancelToken:new R(st=>{this.cancel=st})}).then(st=>{var ft,ut,ht;this.noDataText="没有更多内容了",this.isLoading=!1,this.noRepComLike=!1,this.noListText="";const ot=st.data,at=this.weiboData;let ct=[];if(r==="approvalComments"&&(ot!=null&&ot.data)&&(ot.max_id=ot.data.max_id,ot.total_number=ot.data.total_number,ot.data.comments&&ot.data.comments.length&&(this.approvalTips=`共${ot.total_number}条待审评论（已隐藏所有回复），去”评论精选”中批量管理`,ot.data=ot.data.comments,ot.data.forEach(pt=>{pt.button={text:"通过审核"}}))),r==="aiComments"&&(ot!=null&&ot.data)&&(ot.max_id=ot.data.max_id,ot.total_number=ot.data.total_number,ot.data.comments&&ot.data.comments.length&&(this.aiTips="你已开启【评论智能助手】，点击进行批量管理",ot.data=ot.data.comments,ot.data.forEach(pt=>{pt.button={text:"通过审核"}}))),this.page===1&&ot.tip_msg&&this.curTab==="comment"&&(this.tipMsg=ot.tip_msg),this.page===1&&((ft=ot==null?void 0:ot.data)==null?void 0:ft.length)===0&&this.curTab==="comment"){this.isMy&&this.checkComment?(this.filterGroup.push({isDefault:1,type:"approvalComments",scheme:"",title:"待审评论"}),this.getList("",this.approvalCommentsType)):this.isMy&&this.checkAiComment&&(this.filterGroup.push({isDefault:1,type:"aiComments",scheme:"",title:"待审评论"}),this.getList("",this.aiCommentsType)),ot.trendsText&&(this.noRepComLike=!0,this.$emit("showScrollBottom",!1),this.noListText=ot.trendsText);return}if(this.curTab==="repost"&&this.page<=ot.max_page||ot.data&&ot.data.length||ot.max_id&&this.curTab==="comment"){if(ct=ot.data,this.curTab==="repost"?(at.reposts_count=ot.total_number,at.reposts_count_format=shortNum$1(this.weiboData.reposts_count),this.maxPage=ot.max_page,this.page===1&&ot.hot_reposts_total&&(this.hotRepostTotal=ot.hot_reposts_total)):this.curTab==="comment"?(this.isMy&&this.checkComment&&ot.filter_group&&ot.filter_group.length&&ot.filter_group.push({isDefault:0,type:"approvalComments",scheme:"",title:"待审评论"}),this.isMy&&this.checkAiComment&&ot.filter_group&&ot.filter_group.length&&ot.filter_group.push({isDefault:0,type:"aiComments",scheme:"",title:"评论智能助手"}),this.filterGroup.length===0&&ot.filter_group&&ot.filter_group.length&&this.page===1&&(this.filterGroup=ot.filter_group,this.curTabIndex=this.filterGroup.findIndex(pt=>+pt.isDefault==1)),ot.total_number>=0&&this.weiboData.associated_type!==2&&(at.comments_count=ot.total_number,at.comments_count_format=shortNum$1(this.weiboData.comments_count)),this.page===1&&ot.header_text&&(this.headerText=ot.header_text),ct.forEach(pt=>{pt.url_struct&&pt.url_struct.length&&pt.url_struct[0].pic_ids&&pt.url_struct[0].pic_ids.length&&(pt.pics=pidToImgs$1(pt.url_struct[0].pic_ids),pt.pics=pt.pics.map(gt=>{var mt;return(mt=gt.url)!=null&&mt.match(/\.gif/)&&(gt.url=gt.large.url),gt}))})):this.curTab==="attitude"&&this.weiboData.associated_type!==2&&(at.attitudes_count=ot.total_number,at.attitudes_count_format=shortNum$1(this.weiboData.attitudes_count)),this.$emit("update:weiboData",at),this.page===1&&ot.tip_msg&&(this.tipMsg=ot.tip_msg),this.page===1&&!o&&(this.commentlistPos=this.$refs.rcListEle.getBoundingClientRect().top,this.goAnchor()),this.page>=2&&!this.config.isNormal){this.isNoData=!1,this.showNotLoginBottom=!0;return}this.list=this.list.concat(ct),this.max_id=ot.max_id,this.curTab==="comment"&&ot.max_id!==void 0&&ot.data.length===0||this.curTab==="repost"&&this.page<ot.max_page&&ot.data.length===0?this.$nextTick(()=>{this.isLoading=!1,this.loadMoreManuel=!0}):this.curTab==="repost"?this.$nextTick(()=>{ot.max_page!==void 0&&(this.list.length?this.isLoading=this.page<=ot.max_page:this.loadMoreManuel=!0)}):this.isLoading=!0,this.curTab==="comment"&&this.max_id!==0&&ot.data.length>0&&(this.isLoading=!1,this.$nextTick(()=>{this.isLoading=!0})),this.pageAdd=!0,this.$emit("showScrollBottom",!1)}if(this.page===1&&this.isMy&&this.checkComment&&this.curTab==="comment"&&this.filterGroup.length===0){this.filterGroup.push({isDefault:1,type:"approvalComments",scheme:"",title:"待审评论"}),this.getList("",this.approvalCommentsType);return}if(this.page===1&&this.isMy&&this.checkAiComment&&this.curTab==="comment"&&this.filterGroup.length===0){this.filterGroup.push({isDefault:1,type:"aiComments",scheme:"",title:"评论智能助手"}),this.getList("",this.aiCommentsType);return}if(this.curTab==="comment"&&!this.isMy&&this.checkComment&&ot.data&&ot.data.length===0&&this.page===2){this.isLoading=!1,this.isRetry=!1,this.noRepComLike=!0,this.$emit("showScrollBottom",!1),this.noListText="博主已开启评论精选";return}if(this.curTab==="comment"&&!this.isMy&&this.checkAiComment&&ot.data&&ot.data.length===0&&this.page===2){this.isLoading=!1,this.isRetry=!1,this.noRepComLike=!0,this.$emit("showScrollBottom",!1),this.noListText="博主已开启评论智能助手";return}this.curTab==="repost"&&(this.page>=this.maxPage||this.curTab!=="repost"&&ot.data&&ot.data.length===0)&&(this.isLoading=!1,this.isRetry=!1,this.isNoData=!0,this.$emit("showScrollBottom",!0)),this.curTab==="comment"&&ot.max_id===0&&(this.isLoading=!1,this.isRetry=!1,this.isNoData=!0,ot.trendsText&&(this.noDataText=ot.trendsText),this.$emit("showScrollBottom",!0)),(this.curTab==="attitude"&&ot.data&&ot.data.length===0&&this.page>1||this.list.length===ot.total_number)&&(this.isLoading=!1,this.isRetry=!1,this.isNoData=!0,this.$emit("showScrollBottom",!0)),((this.curTab==="repost"&&!ot.next_cursor||this.curTab==="comment"&&!ot.max_id||this.curTab==="attitude"&&ot.total_number===0)&&this.list.length===0&&ot.total_number===0||this.page===1&&this.list.length===0&&ot.empty_tip)&&(this.noRepComLike=!0,this.$emit("showScrollBottom",!1),this.curTab==="repost"?this.noListText=ot.empty_tip?ot.empty_tip:"快来转发精彩内容吧":this.curTab==="comment"?this.approvalCommentsType||this.aiCommentsType?this.noListText="暂无需要审核的评论":!this.isMy&&this.checkComment?this.noListText="博主已开启评论精选":!this.isMy&&this.checkAiComment?this.noListText="博主已开启评论智能助手":this.noListText="暂无评论，发表你的评论或看看推荐吧":this.curTab==="attitude"&&((ht=(ut=this.weiboData)==null?void 0:ut.customIcons)!=null&&ht.find(pt=>pt.name==="like")?this.noListText="":this.noListText="还没有人赞过")),this.isChangeId=!1,this.pageAdd&&(this.page++,this.pageAdd=!1)}).catch(st=>{st.message&&(this.isLoading=!1,this.isRetry=!0)})}
```

## E16

桌面评论回复列表 / getList。[desktop-index-Xve1TSN5.js:670:94223](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670)，offset `4194172..4195210`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){this.cancel&&this.cancel(),this.isLoading=!0,this.isRetry=!1;const n={},r=this.$http.CancelToken;if(this.filterGroup&&this.filterGroup.length){const o=this.filterGroup[this.curTabIndex].param,c=o.split("=")[0],u=o.split("=")[1];n[c]=u}this.$http.get("/ajax/statuses/buildComments",{params:or(Nn({},n),{is_reload:1,id:this.commentData.id,is_show_bulletin:2,is_mix:1,fetch_level:1,max_id:this.max_id,count:20,anchor_id:this.rid,uid:this.weiboData.user.id,locale:getLocalLang()}),cancelToken:new r(o=>{this.cancel=o})}).then(o=>{if(this.isLoading=!1,o.data&&o.data.ok>0){const c=o.data,u=c.data;this.filterGroup.length===0&&c.filter_group&&c.filter_group.length&&(this.filterGroup=c.filter_group,this.curTabIndex=this.filterGroup.findIndex(d=>+d.isDefault==1)),this.list=this.list.concat(u),this.isLoading=!0,this.max_id=c.max_id,this.totalNumber=c.total_number,(c.max_id===0||u&&u.length===0)&&(this.isLoading=!1,this.isRetry=!1,this.showBottom=!0)}else this.isLoading=!1,this.isRetry=!1}).catch(()=>{this.isLoading=!1,this.isRetry=!0})}
```

## E17

桌面长文展开 / handleExpand。[desktop-index-Xve1TSN5.js:662:19081](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662)，offset `3986066..3987432`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){this.$http.get("/ajax/statuses/longtext",{params:{id:this.id}}).then(n=>{var r,o,c,u,d,R,xe,st,ot,at,ct,ft;if(n.data&&n.data.ok&&n.data.data){const ut=this.data,ht=n.data.data;if(ht&&ht.longTextContent){if(this.is_markdown=ht.isMarkdown,ut.longTextContent_raw=ht.longTextContent_raw,this.data.repostText=`//@${this.data.user.screen_name}:${this.data.longTextContent_raw||this.data.text_raw}`,ut.longTextContent=this.transText(ht.longTextContent,ht.topic_struct,ht.url_struct,ht.isAd,ht.isMarkdown,(c=(o=(r=this.data)==null?void 0:r.page_info)==null?void 0:o.media_info)==null?void 0:c.duration,(d=(u=this.data)==null?void 0:u.page_info)==null?void 0:d.object_type),this.$attrs.absstr)try{ut.longTextContent=this.formatAbsStr(this.data.longTextContent,this.$attrs.absstr)}catch(pt){console.error(pt)}this.$attrs.single?this.textContent=this.data.longTextContent:this.textContent=`${this.data.longTextContent}<span class="collapse">收起</span>`}else this.textContent=this.transText(`${escape$2(this.data.text_raw)}<span class="collapse">收起</span>`,this.topic,this.url,(R=this.data)==null?void 0:R.isAd,(xe=this.data)==null?void 0:xe.isMarkdown,(at=(ot=(st=this.data)==null?void 0:st.page_info)==null?void 0:ot.media_info)==null?void 0:at.duration,(ft=(ct=this.data)==null?void 0:ct.page_info)==null?void 0:ft.object_type);this.$emit("updateText",this.textContent)}})}
```

## E18

移动正文请求 / getWB。[mobile-statusLite.573aed89.js:1:4850](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `4849..5100`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(t){var e=this;this.$http.get("statuses/show",{params:{id:this.$route.params.id}}).then((function(i){i.data&&i.data.ok>0?(e.setCurWeiboData(e.initCurWeiboData(i.data.data)),e.$data.item=e.curWeiboData):e.showEmpty=!0,t?t():e.afterGetData()}))}
```

## E19

移动长文展开 / spreadLongText。[mobile-statusLite.573aed89.js:1:5169](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `5168..5567`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(t){var e=this,i=arguments.length>1&&void 0!==arguments[1]&&arguments[1],a=this.curWeiboData;this.$http.get("statuses/extend",{params:{id:t}}).then((function(t){if(t.data&&t.data.ok>0){var o=t.data.data;a&&a.isLongText&&!i&&(a.text=o.longTextContent),a&&a.retweeted_status&&a.retweeted_status.isLongText&&i&&(a.retweeted_status.text=o.longTextContent)}e.setCurWeiboData(a),e.$data.item=a}))}
```

## E20

移动正文互动接口选择器。[mobile-statusLite.573aed89.js:1:15641](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `15640..15850`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
var u={repost:"api/statuses/repostTimeline",comment:"comments/hotflow",attitude:"api/attitudes/show"},m=0,d=0,l=!1,p={data:function(){return{nav:[{title:"转发",type:"repost"},{title:"评论",type:"comment"},{title:"赞
```

## E21

移动正文互动首页 / firstLoad。[mobile-statusLite.573aed89.js:1:17155](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `17154..17960`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(){var t=this;l=!1,this.requesting=!0;var e=this.curtab,i={};"comment"===e?i={id:this.curWeiboData.id,mid:this.curWeiboData.id,max_id_type:0}:Object.assign(i,{id:this.curWeiboData.id,page:1}),this.$http.get(u[e],{params:i}).then((function(i){var a=t.curWeiboData,o=i.data.data;t.requesting=!1,i.data&&i.data.ok>0?(m=o.max_id||m,d=o.max_id_type||d,o.data&&o.data.length>0&&(t.$set(a,e,o.data),t.$set(a,"".concat(e,"s_count"),o.total_number),t.$set(a,"".concat(e,"Page"),1),t.$set(a,"".concat(e,"MaxPage"),o.max)),o.hot_data&&o.hot_data.length>0&&t.$set(a,"repostHot",o.hot_data)):"repost"===t.curtab?t.noText=i.data.msg&&i.data.msg?i.data.msg:"快来转发精彩内容吧":"comment"===t.curtab?t.noText=i.data.msg&&i.data.msg?i.data.msg:"快来发表你的评论吧":t.noText=i.data.msg||"接口错误"})).catch((function(){t.requesting=!1}))}
```

## E22

移动正文互动分页 / loadmorePage。[mobile-statusLite.573aed89.js:1:17975](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `17974..18778`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(){var t=this;if(!(this.requesting||l||this.noText)){var e=this.curtab,i=this.curWeiboData["".concat(e,"Page")]+1,a=this.curWeiboData["".concat(e,"MaxPage")];if("comment"!==e&&i<=a||"comment"===e&&0!==m){this.requesting=!0;var o={};"comment"===e?o={id:this.curWeiboData.id,mid:this.curWeiboData.id,max_id:m,max_id_type:d}:Object.assign(o,{id:this.curWeiboData.id,page:i}),this.$http.get(u[e],{params:o}).then((function(a){if(t.requesting=!1,a.data.ok>0){var o=t.curWeiboData,n=a.data.data;m=n.max_id,d=n.max_id_type,n.data&&n.data.length>0&&(o[e]=o[e].concat(n.data),o["".concat(e,"s_count")]=n.total_number,o["".concat(e,"Page")]=i,o["".concat(e,"MaxPage")]=n.max),n.hot_data&&n.hot_data.length>0&&(o.repostHot=o.repostHot.concat(n.hot_data))}else l=!0})).catch((function(){t.requesting=!1}))}}}
```

## E23

移动评论回复列表 / firstGetSecCommentData。[mobile-statusLite.573aed89.js:1:30402](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `30401..31022`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(){var t=this;this.loading=!0,this.$http.get("comments/hotFlowChild",{params:{cid:this.$route.query.cid,max_id:this.maxId,max_id_type:this.maxIdType}}).then((function(e){if(e.data&&e.data.ok>0&&e.data.data){var i=t.curWeiboData;i.maxId=e.data.max_id,i.maxIdType=e.data.max_id_type,i.maxpage=e.data.max,t.loading=!1,i.page=1,t.commentLists=e.data.data,i.commentLists=t.commentLists,t.$route.params.comment||(i.rootComment=e.data.rootComment[0]),i.comTitle="".concat(e.data.total_number,"条回复"),i.replyPlace="回复@".concat(e.data.rootComment[0].user.screen_name,":")}else t.loading=!1}),(function(){this.loading=!1}))}
```

## E24

桌面用户资料读取 / fetchUser。[desktop-index-Xve1TSN5.js:706:78841](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706)，offset `5063628..5063896`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){const{id:n}=this.$route.params;this.$http.get("/ajax/profile/info",{params:{uid:n}}).then(r=>{r.data.ok>0&&(this.userInfo=r.data.data.user,this.$store.dispatch("setVerifiedType",this.userInfo.verified_type),this.$store.dispatch("setProfileUid",this.userInfo.id))})}
```

## E25

个人主页粉丝／关注及累计转评赞字段渲染。[desktop-index-Xve1TSN5.js:749:121823](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749)，offset `5369096..5373646`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
:"old","style-type":"none",class:normalizeClass([!d.blockOrBlockMe&&!o.abnormalBlock&&n.$style.alink,!d.blockOrBlockMe&&!o.abnormalBlock&&n.$style.pointer]),href:!d.blockOrBlockMe&&!o.abnormalBlock&&d.getFansHref(o.user,"fans"),onClick:r[2]||(r[2]=withModifiers(Et=>!d.blockOrBlockMe&&!o.abnormalBlock&&d.goSubPage("fans"),["prevent"]))},{default:withCtx(()=>[createBaseVNode("span",{class:normalizeClass(n.$style.h5)},[createBaseVNode("span",null,toDisplayString(o.user.followers_count_str),1),r[17]||(r[17]=createTextVNode("粉丝 "))],2)]),_:1},8,["class","href"]),createVNode(ft,{"link-type":"old","style-type":"none",class:normalizeClass([!d.blockOrBlockMe&&!o.abnormalBlock&&n.$style.alink,!d.blockOrBlockMe&&!o.abnormalBlock&&n.$style.pointer]),href:!d.blockOrBlockMe&&!o.abnormalBlock&&d.getFansHref(o.user),onClick:r[3]||(r[3]=withModifiers(Et=>!d.blockOrBlockMe&&!o.abnormalBlock&&d.goSubPage(),["prevent"]))},{default:withCtx(()=>[createBaseVNode("span",{class:normalizeClass(n.$style.h5)},[createBaseVNode("span",null,toDisplayString(d.fansFormat(o.user.friends_count)),1),r[18]||(r[18]=createTextVNode("关注 "))],2)]),_:1},8,["class","href"]),o.user.status_total_counter?(openBlock(),createBlock(ft,{key:0,"link-type":"old","style-type":"none",class:normalizeClass([n.$style.statusCounter]),onMouseenter:r[4]||(r[4]=Et=>d.onShowStatPanel(!0)),onMouseleave:r[5]||(r[5]=Et=>d.onShowStatPanel())},{default:withCtx(()=>[createBaseVNode("span",{class:normalizeClass([n.$style.h5])},[createBaseVNode("span",null,toDisplayString(o.user.status_total_counter.total_cnt_format),1),r[19]||(r[19]=createTextVNode("转评赞 "))],2),u.statusCounterVisible?(openBlock(),createElementBlock("div",{key:0,class:normalizeClass(n.$style.statusCounterLayer)},[createBaseVNode("img",{src:d.statusCounterBgUrl},null,8,_hoisted_2$R),createBaseVNode("div",{class:normalizeClass(n.$style.title)}," 转/评/赞数据 ",2),createBaseVNode("div",{class:normalizeClass(n.$style.title1)},[r[20]||(r[20]=createTextVNode(" 累计获得")),createBaseVNode("span",null,toDisplayString(o.user.status_total_counter.total_cnt),1),r[21]||(r[21]=createTextVNode("个转评赞 "))],2),createVNode(ct,{class:normalizeClass([n.$style.title2,n.$style.repost])},{default:withCtx(()=>[createBaseVNode("span",{class:normalizeClass(n.$style.label)},"累计转发量",2),createBaseVNode("span",{class:normalizeClass(n.$style.count)},toDisplayString(o.user.status_total_counter.repost_cnt),3)]),_:1},8,["class"]),createVNode(ct,{class:normalizeClass([n.$style.title2,n.$style.cmt])},{default:withCtx(()=>[createBaseVNode("span",{class:normalizeClass(n.$style.label)},"累计评论量",2),createBaseVNode("span",{class:normalizeClass(n.$style.count)},toDisplayString(o.user.status_total_counter.comment_cnt),3)]),_:1},8,["class"]),createVNode(ct,{class:normalizeClass([n.$style.title2,n.$style.like])},{default:withCtx(()=>[createBaseVNode("span",{class:normalizeClass(n.$style.label)},"累计获赞",2),createBaseVNode("span",{class:normalizeClass(n.$style.count)},toDisplayString(o.user.status_total_counter.like_cnt),3)]),_:1},8,["class"])],2)):createCommentVNode("",!0)]),_:1},8,["class"])):createCommentVNode("",!0)]),_:1},8,["class"])]),_:1}),d.blockOrBlockMe?createCommentVNode("",!0):(openBlock(),createElementBlock(Fragment,{key:0},[o.isOwner?createCommentVNode("",!0):(openBlock(),createBlock(pt,{key:0,show:u.show,"onUpdate:show":r[6]||(r[6]=Et=>u.show=Et),specialFo:o.user.special_follow,hasGroup:"",uid:o.user.idstr,remark:o.user.remark,user:o.user,"onUpdate:specialFo":r[7]||(r[7]=Et=>d.onUpdateSpecialFo(Et)),onSpfollowChange:d.spfollowChange,onFollowChange:d.handleFollowChange,onMouseenter:d.handleMove,onMouseleave:d.handleLeave,onSetGroup:r[8]||(r[8]=Et=>d.handleGroupVisible(!0)),onSetRemark:d.handleSetRemark},{default:withCtx(()=>[createVNode(ht,{mode:"all",class:normalizeClass(n.$style.btn3),sort:o.user.following?"line":"flat",kind:o.user.following?"default":"primary",size:"m",user:o.user,following:o.user.following,uid:o.user.idstr,doFoAction:!0,foToast:!0,followedBy:o.user.follow_me,showSpecialFo:!0,specialFo:o.user.special_follow,page:"profile",lpage:n.lpage,onIsFollowing:d.handleFollowChange},null,8,["class","sort","kind","user","following","uid","followedBy","specialFo","lpage","onIsFollowing"])]),_:1},8,["show","specialFo","uid","remark","user","onSpfollowChange","onFollowChange","onMouseenter","onMouseleave","onSetRemark"])),createVNode(ft,{"link-type":"old","style-type":"none",target:"_blank",href:`https://api.weibo.com/chat/#/chat?to_uid=${o.user.id}&source_from=`},{default:withCtx(()=>[o.isOwner?createComm
```

## E26

个人微博、个人搜索、原创、热门与赞过的微博 / getData。[desktop-index-Xve1TSN5.js:749:96062](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749)，offset `5343335..5345764`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n=0,r=!1,o=!1){var d;this.isLoading=!0,this.isRetry=!1;let c="/ajax/statuses/mymblog";n===0?this.searchParams.q&&(c="/ajax/profile/searchblog"):n===3?c="/ajax/statuses/likelist":n===2?c="/ajax/profile/myhot":(n===4||n===5)&&(c="/ajax/statuses/searchProfile");let u={uid:this.owner_uid,page:this.page,feature:n,since_id:this.since_id};return(n===0||n===4)&&(u=Nn(Nn({},u),this.searchParams),n===4&&delete u.feature),n===5&&(u.hasori=1,u.uid=(d=this.user)==null?void 0:d.id,delete u.feature),this.loadMoreManuel=!1,this.$http.get(c,{params:u}).then(R=>{if(R.data.ok>0){const{list:xe,status_visible:st,bottom_tips_visible:ot,bottom_tips_text:at,since_id:ct,absstr:ft,total:ut,hotCollection:ht}=R.data.data;if(this.total=ut,ht&&this.page===1&&n===0?this.hotCollection=ht:this.hotCollection=null,ft?this.searchAbsstr=ft:this.searchAbsstr="",this.since_id=ct,this.page===1&&ut>=0&&(n===4?this.title="为您搜索到以下微博：":n===0&&u.q?this.title=`搜索到 ${ut} 条微博`:n===5?this.title="原创微博":this.title=`全部微博（${ut}）`),r&&window.scrollTo(0,0),o&&(this.data=[]),this.data=this.data.concat(xe),ot){this.isOver=!0,this.isLoading=!1,this.isNoData=!0,this.noDataText=at||"博主设置仅展示半年内的微博",this.data.length===0&&(this.emptyText=this.noDataText),this.data.length===0&&(this.isEmpty=!0);return}if(xe.length===0&&this.since_id&&this.since_id!==-1&&(this.isEmpty=!1,this.data.length===0&&(this.isLoading=!1,this.isEmpty=!0),this.loadMoreManuel=!0),xe.length===0&&this.since_id&&this.since_id===-1||xe.length===0&&!this.since_id){if(this.isOver=!0,this.isLoading=!1,this.showSkeleton=!1,this.data.length===0)(n===4||n===5)&&ut>20&&this.page===1?(this.isEmpty=!1,this.isLoading=!0,this.isOver=!1,this.loadmore=!0,this.page++,this.getData(this.mblogType)):this.isEmpty=!0;else{if(st&&!this.isOwner){this.isNoData=!0,this.noDataText="博主设置仅展示半年内的微博";return}this.isNoData=!0,this.noDataText="没有更多内容了~去其他页面看看吧"}return}if(n===3)if(this.isOwner)for(const pt of xe)pt.deleted&&(pt.deletedData={type:"liked",text:"删除"});else xe.splice(xe.findIndex(pt=>+pt.deleted==1),1);if(this.page>=2&&!this.config.isNormal){this.isNoData=!1,this.showNotLoginBottom=!0,this.isLoading=!1;return}this.page++}}).catch(R=>{var xe,st,ot,at;((xe=R==null?void 0:R.response)==null?void 0:xe.status)===403&&((ot=(st=R==null?void 0:R.response)==null?void 0:st.data)!=null&&ot.message)&&(this.emptyText=(at=R.response.data)==null?void 0:at.message,this.isEmpty=!0),this.isLoading=!1,this.isRetry=!0})}
```

## E27

桌面搜索容器初始页 / initData。[desktop-index-Xve1TSN5.js:772:128690](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772)，offset `5866510..5867153`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){this.$http.get("/ajax/search/all",{params:{containerid:this.containerid,page:1,count:20,mark:this.curWeiboData.mark}}).then(n=>{if(n.data&&n.data.ok){const r=n.data.data;r&&(r.cardlist_title&&(this.title=r.cardlist_title),r.channel_list&&r.channel_list.length&&(this.channelList=r.channel_list,this.getCurIndex(),this.channelList[this.curIndex]&&(this.channelId=this.channelList[this.curIndex].id)),r.cards&&r.cards.length&&(this.cards=r.cards),r.head_data&&r.head_data.title&&(this.headData=r.head_data),this.$Bus.$emit("handleSearchNav",{type:"init",title:this.title,cards:this.cards,headData:this.headData,channelId:this.channelId}))}})}
```

## E28

关注信息流内搜索 / setSearchStatuses。[desktop-index-Xve1TSN5.js:670:151411](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670)，offset `4251360..4252132`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n,r){this.isLoading=!0,this.isRetry=!1,this.isNoData=!1,this.isEmpty=!1,this.search.params=n,r!=="loadmore"&&(this.search.page=1,this.search.count=-1,this.search.loading=!0),this.$http.get("/ajax/statuses/search",{params:or(Nn({},n),{atten:1,count:10,page:this.search.page})}).then(c=>{r!=="loadmore"&&(this.list=[],this.resetContentScroll());const{statuses:u,total_number:d,absstr:R}=c.data;for(let xe=0;xe<u.length;xe++){const st=u[xe];this.list.find(ot=>ot.mid===st.mid)||this.list.push(st)}d===this.list.length||!u.length?(this.isLoading=!1,this.isNoData=!0):this.search.page++,this.search.absstr=R,this.search.result=!0,this.search.count=d,u.length===0&&d===0&&(this.isEmpty=!0)}).catch(()=>{this.isRetry=!0,this.isLoading=!1}).finally(()=>{this.search.loading=!1})}
```

## E29

收藏列表读取与分页 / zt。[desktop-index-Xve1TSN5.js:749:50157](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749)，offset `5297430..5298072`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
function zt(tn,ln){return Kr(this,null,function*(){const Cn=++Ct;R.value=[],xe.value=!0,st.value=!1,ot.value=!1;try{const pn=yield o.$http.get("/ajax/favorites/all_fav",{params:{page:tn,tid:ln,with_total:!0}});if(Cn!==Ct)return;if(xe.value=!1,!(pn!=null&&pn.data)||+pn.data.ok<=0){ot.value=!0;return}const en=pn.data.data;ct.value=It(pn.data.count,ct.value),ft.value=Ft(en.total_number),ut.value=Ft(pn.data.total_page,Math.ceil(ft.value/ct.value));const nn=Math.max(1,ut.value);if(tn>nn){wt="",u.replace({name:"fav",query:Yt(nn)});return}R.value=en.status||[],ot.value=R.value.length===0}catch(pn){Cn===Ct&&(xe.value=!1,st.value=!0,wt="")}})}
```

## E30

关注分组成员列表 / useFeed。[desktop-index-Xve1TSN5.js:706:49931](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706)，offset `5034718..5035383`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
function useFeed(n,{tabIndex:r,tabs:o,tabId:c,groupCheckedList:u}){const d=ref$1([]),R=ref$1(!0),xe=ref$1(!1),st=ref$1(!1),ot=reactive({page:1}),at=ft=>{n.$http.get("/ajax/profile/getGroupMembers",{params:Nn({list_id:o.value[r.value].idstr},ft)}).then(ut=>{if(ut.data.ok>0){const ht=ut.data.data;if(d.value=[...d.value,...ht.users],ht.users.length===0&&d.value.length===0){R.value=!1,st.value=!0;return}(+ht.next_cursor==0||ht.users.length===0)&&(R.value=!1,xe.value=!0)}})},ct=()=>{ot.page+=1,at(Nn({},ot))};return watch(c,()=>{ot.page=1,d.value=[],R.value=!0,xe.value=!1,st.value=!1,at(Nn({},ot))}),{isLoading:R,isNoData:xe,isEmpty:st,loadMoreData:ct,feedData:d}}
```

## E31

表情配置加载 / getInitData。[desktop-index-Xve1TSN5.js:344:54806](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344)，offset `1191341..1191757`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){var n;this.newEmoticon.length||((n=this==null?void 0:this.composerConfig)!=null&&n.emoticon[this.language]?this.newEmoticon=this.composerConfig.emoticon[this.language]:this.$http.get("/ajax/statuses/config").then(r=>{var o,c;r.data.ok&&((c=(o=r.data)==null?void 0:o.data)!=null&&c.emoticon[this.language])&&(this.newEmoticon=r.data.data.emoticon[this.language],this.setComposerConfig(r.data.data),this.tab(0))}))}
```

## E32

面板排除仅解析分组 / handleEmotion。[desktop-index-Xve1TSN5.js:344:55289](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344)，offset `1191824..1191917`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){const n={};for(const[r,o]of Object.entries(this.newEmoticon))r!=="仅解析"&&(n[r]=o);return n}
```

## E33

正文表情渲染 / transEmoji。[desktop-index-Xve1TSN5.js:574:1103](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L574)，offset `3634352..3634781`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n){var d,R,xe;const r=(R=(d=this==null?void 0:this.composerConfig)==null?void 0:d.emoticonRender)==null?void 0:R[n];if(typeof r=="string"&&r){const st=escape$2(n);return`<img alt="${st}" title="${st}" src="${escape$2(r)}" />`}const c=this.formateEmoji([],(xe=this==null?void 0:this.composerConfig)==null?void 0:xe.emoticon).find(st=>st.phrase===n),u=n.slice(1,-1);return c?`<img alt="[${u}]" title="[${u}]" src="${c.url}" />`:n}
```

## E34

正文递归遍历完整表情目录 / formateEmoji。[desktop-index-Xve1TSN5.js:574:3107](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L574)，offset `3636356..3636473`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n,r){for(const o in r)if(typeof r[o]=="object"&&r[o]!==null)this.formateEmoji(n,r[o]);else{n.push(r);break}return n}
```

## E35

移动表情目录模块引用及最近使用初始化。[mobile-composer-miniComposer.0edb042d.js:1:13745](../../work/frontend_trace_2026-10-09/sources/mobile-composer-miniComposer.0edb042d.js#L1)，offset `13744..15394`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/composer-miniComposer.0edb042d.js)。SHA-256：`e5d948f845eeafd84e865ea8e8b1a67c2debba25d55d7cacd02855486d7b6382`。

```javascript
var p={default:n("7851"),others:n("b1f1"),emoji:n("7694"),movies:n("3579"),doraemon:n("bbf1"),lxh:n("1b8b")},v={default:"爱你",others:"佩奇",emoji:"😂",movies:"小红花",doraemon:"哆啦A梦吃惊",lxh:"羞嗒嗒"},b=n("2755"),x="H5_COMPOSE_USED_EMOTION",P=21,y={name:"used",text:"最近使用的表情",cur:!1,deltaX:0},C=[],_={data:function(){return{inactive:!1,emotionPages:[],dragging:!1,pageWidth:0,pageIndex:0,usedEmotions:[],transiting:!1}},created:function(){var t=this;if(document.body.addEventListener("click",t.hideEmotion),o["a"].hasData(x)){var e=o["a"].getData(x),n=e.split(",");this.usedEmotions=n.filter((function(t){return b[t]||l(t)})),o["a"].setData(x,this.usedEmotions.join(","));var i=g({emotions:[].concat(this.usedEmotions)},y);this.emotionPages.unshift(i)}function a(e){var n=p[e];"emoji"===e&&(n=p[e].filter((function(t){return l(t)})));var i=Object(s["a"])(new Set(n));while(i&&i.length)t.emotionPages.push({name:e,hideEmotion:v[e],cur:!1,deltaX:0,emotions:i.splice(0,P)})}for(var r in p)a(r);this.init()},activated:function(){this.inactive=!1},deactivated:function(){var t=[].concat(this.usedEmotions);"used"===this.emotionPages[0].name?this.emotionPages[0].emotions=t:t.length>0&&(this.emotionPages.unshift(g({emotions:t},y)),this.pageIndex++),this.inactive=!0},mounted:function(){var t=this;this.$nextTick((function(){t.onResize(),window.addEventListener("resize",t.resize)}))},computed:{nextIndex:function(){return(this.pageIndex+1)%this.emotionPages.length},prevIndex:function(){return(this.pageIndex-1+this.emotionPages.length)%this.emotionPages.length},curGroupPageIndex:function(){var t=this,e=-1;return this.emotionPages.some((function(n,i,a){var s=a[t.p
```

## E36

表情转为字面文本与最近使用存储 / clickEmotion。[mobile-composer-miniComposer.0edb042d.js:1:16381](../../work/frontend_trace_2026-10-09/sources/mobile-composer-miniComposer.0edb042d.js#L1)，offset `16380..16680`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/composer-miniComposer.0edb042d.js)。SHA-256：`e5d948f845eeafd84e865ea8e8b1a67c2debba25d55d7cacd02855486d7b6382`。

```javascript
function(t){if(!this.transiting){var e=b[t]&&"→_→"!==t?"[".concat(t,"]"):t;this.$emit("callback",e);var n=this.usedEmotions.indexOf(t);n>-1?this.usedEmotions.splice(n,1):this.usedEmotions.length>P-1&&this.usedEmotions.pop(),this.usedEmotions.unshift(t),o["a"].setData(x,this.usedEmotions.join(","))}}
```

## E37

桌面初始化与未读计数轮询 / useEntry。[desktop-index-Xve1TSN5.js:775:321578](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `6219190..6220393`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
function useEntry(){return Kr(this,null,function*(){useLoginStatus(),useDetect(),useHeartbeatPacket();const n=useStore();function r(c){let u={};try{u=JSON.parse(localStorage.getItem("autoplaySigns")||"")||{}}catch(d){}n.dispatch("updateRecomAutoplay",!!u[c])}function o(){jsonp("https://rm.api.weibo.com/2/remind/push_count.json?trim_null=1&with_dm_group=1&with_reminding=1&with_settings=1&exclude_attitude=1&with_chat_group_notice=1&source=339644097&with_chat_group=1&with_dm_unread=1",{},(c,u)=>{var d;if(!c&&u&&u.code===1&&u.data){const R=calcChatProUnread(u,(d=window.$CONFIG)==null?void 0:d.flags.get_unfollow_message);n.dispatch("updateUnread",or(Nn({},u.data),{chatPro:R}))}})}onBeforeMount(()=>Kr(this,null,function*(){let c=window.$CONFIG;c||(c=(yield axios.get("/ajax/getSpaConfig")).data.data,window.$CONFIG=c),window.$CONFIG.serverTime&&(window.$CONFIG.diffTime=+new Date-window.$CONFIG.serverTime),n.dispatch("updateConfig",c),exposureBatchService.init({onIntervalReport:apiReporter.reportInterval,onBeaconReport:apiReporter.reportBeacon,interval:15e3});const u=Nn({},c);c!=null&&c.isNormal&&(o(),setInterval(()=>{o()},30*1e3),document.addEventListener("visibilitychange",o)),r(u.uid)}))})}
```

## E38

桌面配置刷新 / useHeartbeatPacket。[desktop-index-Xve1TSN5.js:775:319732](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `6217344..6218242`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
function useHeartbeatPacket(){var d,R;let n;"BroadcastChannel"in window&&((R=(d=window.$CONFIG)==null?void 0:d.flags)!=null&&R.broadcast)&&(n=new BroadcastChannel("WEIBO_HEARTBEAT"));const r=xe=>{n&&n.postMessage(xe)},o=()=>{var st;(Date.now()-(((st=window==null?void 0:window.$REFRESHCONFIG)==null?void 0:st.time)||0))/interval>=1&&axios.get("/ajax/config/get_config").then(ot=>{var at;if((at=ot==null?void 0:ot.data)!=null&&at.data){const ct=ot.data.data;window.$REFRESHCONFIG={data:ct,time:Date.now()},r(window.$REFRESHCONFIG)}})},c=()=>{n&&(n.onmessage=function(xe){var ot,at;if(xe.origin==="https://weibo.com"&&((at=(ot=xe==null?void 0:xe.data)==null?void 0:ot.data)!=null&&at.ab_test)){const ct=xe.data;window.$REFRESHCONFIG=ct}})},u=()=>{c(),o(),timer=setInterval(()=>{o()},interval)};return onUnmounted(()=>{n&&n.close(),timer&&clearInterval(timer)}),onMounted(()=>{u()}),{refreshConfig:o}}
```

## E39

移动未读计数轮询 / unreadAction。[mobile-app.e5a067e2.js:1:18051](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1)，offset `18050..18370`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/app.e5a067e2.js)。SHA-256：`10793102c5b394fae48a6a3ea96c4108cb213df349ef256724af87a6ef3b8655`。

```javascript
function(t){function e(){t.rootState.online.online&&r["a"].http.get("/api/remind/unread",{params:{t:+new Date+Math.floor(1e4*Math.random())}}).then((function(e){if(e.data&&e.data.ok>0){var n=e.data.data;n.mention=n.mention_cmt+n.mention_status,t.commit("UPDATE_unRead",n)}}))}B?clearInterval(B):e(),B=setInterval(e,2e4)}
```

## E40

移动配置刷新与 5 分钟阈值。[mobile-app.e5a067e2.js:1:28935](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1)，offset `28934..29314`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/app.e5a067e2.js)。SHA-256：`10793102c5b394fae48a6a3ea96c4108cb213df349ef256724af87a6ef3b8655`。

```javascript
refreshConfigCtrl:function(){var e=this;this.$http.get("api/config").then((function(n){if(t=Date.now(),n.data&&n.data.ok>0){var o=n.data.data;e.updateConfig(o),e.config=Zt(Zt({},e.config),o)}}))},refreshConfig:function(){(!t||Date.now()-t>3e5)&&this.refreshConfigCtrl()}})}).$mount("#app")}r["a"].config.debug="development"===Qt,r["a"].use($t),r["a"].use(q),r["a"].use(Gt),r["a"].
```

## E41

移动聊天轮询常量。[mobile-chat.5eca4190.js:1:12896](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1)，offset `12895..12955`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/chat.5eca4190.js)。SHA-256：`67a15c73b175d84a4f1101d2f6b8d9eaf2889f2719838c10d96371c51e97ca96`。

```javascript
var m=3e3,h=1e3,g=10,p=m,f=0,b=0,v=g,w=null,x=null;function 
```

## E42

聊天初始化 / init。[mobile-chat.5eca4190.js:1:14365](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1)，offset `14364..14611`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/chat.5eca4190.js)。SHA-256：`67a15c73b175d84a4f1101d2f6b8d9eaf2889f2719838c10d96371c51e97ca96`。

```javascript
function(){var e=this;this.getMsg().then((function(t){e.getUserInfo(),w=setInterval((function(){e.getNewMsg()}),h),t&&(e.msgs=t,b=t[t.length-1].id,e.$nextTick((function(){var t=e.$refs.mainBody;t.scrollTop=t.scrollHeight,e.scrollBehavior=1})))}))}
```

## E43

聊天请求封装 / getMsg。[mobile-chat.5eca4190.js:1:14620](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1)，offset `14619..15205`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/chat.5eca4190.js)。SHA-256：`67a15c73b175d84a4f1101d2f6b8d9eaf2889f2719838c10d96371c51e97ca96`。

```javascript
function(e){var t=this,i={count:g};this.$route.query&&this.$route.query.ext&&(i.ext=this.$route.query.ext),this.isGroup?i["gid"]=this.chatId:(i["uid"]=this.chatId,i["unfollowing"]=this.unfollowing),e&&Object.assign(i,e);var n=this.isGroup?"api/groupchat/list":"api/chat/list";return this.$http.get(n,{params:i}).then((function(e){if(e.data.ok){var i=e.data.data;if(t.lastRead=i.last_read_mid||0,t.title=i.title||t.title,i.msgs&&i.msgs.length){var n=t.isGroup?i.msgs:i.msgs.reverse();return i.users&&Object.assign(t.users,i.users),n}}return null})).catch((function(){clearInterval(w)}))}
```

## E44

聊天增量查询与间隔调节 / getNewMsg。[mobile-chat.5eca4190.js:1:15726](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1)，offset `15725..16364`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/chat.5eca4190.js)。SHA-256：`67a15c73b175d84a4f1101d2f6b8d9eaf2889f2719838c10d96371c51e97ca96`。

```javascript
function(){var e=this;if(!(this.newMsgLoading||Date.now()-f<p)){f=Date.now(),this.newMsgLoading=!0;var t={since_id:b,is_continuous:1,count:v};this.getMsg(t).then((function(t){if(e.newMsgLoading=!1,t){p=m;var i=0;if(e.msgs.length)for(var n=e.msgs.length-1;n>=0;n--){if(e.msgs[n].id===b)break;i--}if(i){var a=e.msgs.splice(i),o=C(a,t,"id");e.msgs=e.msgs.concat(o)}else e.msgs=e.msgs.length?e.msgs.concat(t):t;t.length===v?(p=1e3,v=Math.min(v<<1,50)):v=Math.max(v>>1,g);var s=e.$refs.mainBody;s.scrollTop+s.offsetHeight+50>=s.scrollHeight&&e.$nextTick((function(){s.scrollTop=s.scrollHeight})),b=t[t.length-1].id}else p=Math.min(1e4,p+h)}))}}
```

## E45

桌面评论／回复／转发提交路径拼接 / publish。[desktop-index-Xve1TSN5.js:787:4234](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L787)，offset `6662751..6665071`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){return Kr(this,null,function*(){var r,o,c,u,d,R,xe,st;if(this.disabledComment||this.disabledRepost)return;this.ispost=!0;const n=this.data.action==="repost"?"/statuses/normal_repost":this.data.action==="reply"?"/comments/reply":"/comments/create";try{const ot={id:this.data.idstr||this.data.id,cid:this.data.cid,comment:this.comment,pic_id:this.pic_id,is_repost:this.showRepostOption&&this.is_repost?1:0,comment_ori:this.comment_ori?1:0,is_comment:this.is_comment?1:0,actLogScene:this.actLogScene},at=this.capturedSpotlightTime;this.canShowMarkTimeOption&&this.mark_time&&at>=0&&(ot.comment=ot.comment.replace(this.auto_mark_time_text.trim(),"$placeholder[forward_spotlight]$"),ot.forward_spotlights=JSON.stringify([{text:this.formatSpotlightTime(at),time:at*1e3,type:"video_timestamp",mid:String(((r=this.data)==null?void 0:r.idstr)||((o=this.data)==null?void 0:o.id)||""),author_mid:String(((c=this.data)==null?void 0:c.idstr)||((u=this.data)==null?void 0:u.id)||""),object_id:this.markTimeObjectId}])),this.data.action==="reply"&&this.data.lid&&(ot.lid=this.data.lid,ot.luid=this.data.luid),this.data.action==="repost"&&(ot.visible=this.visible,ot.share_id=this.share_id),["create","repost"].includes(this.data.action)&&this.data.mark&&(ot.mark=this.data.mark,ot.rid=this.data.rid,ot.luicode=this.$route.meta.uicode);const ct=yield axios.post(`/ajax${n}`,qs$1.stringify(ot));if(ct&&ct.data&&ct.data.ok>0&&!ct.data.error){const ft=ct.data.msg?ct.data.msg:n==="/statuses/normal_repost"?"转发成功":"评论成功";this.$_w_toast({type:"success",message:ft}),this.$emit("change","close"),this.forCommentList(ct.data),this.data.composerTextCount&&this.setMiniComposerIsNull(!0),Object.assign(this.$data,this.$options.data()),this.time=Date.now(),this.$emit("change","success"),this.$emit("dataChange",!0),this.logs({actType:n==="/statuses/normal_repost"?"repost":"attitude"});const ut=JSON.parse(localStorage.getItem("composer"));ut&&ut.idstr===this.data.idstr&&ut.action===this.data.action&&ut.id===this.data.id&&ut.cid===this.data.cid&&localStorage.setItem("composer",JSON.stringify({}))}}catch(ot){ot.status===400&&((R=(d=ot==null?void 0:ot.response)==null?void 0:d.data)!=null&&R.message)&&this.$_w_toast({type:"warn",message:(st=(xe=ot==null?void 0:ot.response)==null?void 0:xe.data)==null?void 0:st.message})}this.ispost=!1})}
```

## E46

移动迷你评论提交 / send。[mobile-miniComposer.5046c385.js:1:5034](../../work/frontend_trace_2026-10-09/sources/mobile-miniComposer.5046c385.js#L1)，offset `5033..5411`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/miniComposer.5046c385.js)。SHA-256：`55670910cf9f8030bf27115504a848c5e1260d0a67efc02119161dfebea915c4`。

```javascript
function(){var t=this,e={content:this.prefix+this.inputText.trim()},i="";if(this.mid&&(i="api/comments/create",Object.assign(e,{mid:this.mid}),this.cid&&(i="api/comments/reply",Object.assign(e,{cid:this.cid}))),this._events.onSend)return this.$emit("onSend",e),void this.init();i&&this.$http.post(i,e).then((function(e){e.data.ok>0&&(t.init(),t.$emit("success",e.data.data))}))}
```

## E47

移动完整编辑器类型到提交接口映射 / pubinfo。[mobile-composer.b7cc9913.js:1:6402](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1)，offset `6401..6629`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/composer.b7cc9913.js)。SHA-256：`36a7fb04543802ebe93aa942993385f1aab503e037987445a9a8b781369452ca`。

```javascript
function(){var t=this.type,e="",i="未知类型";return 0===t?(e="api/statuses/update",i="原创微博"):1===t?(e="api/statuses/repost",i="转发微博"):2===t?(e="api/comments/create",i="评论微博"):4===t&&(e="api/comments/reply",i="回复评论"),{title:i,url:e}}
```

## E48

移动完整编辑器提交参数 / sendmessage。[mobile-composer.b7cc9913.js:1:10031](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1)，offset `10030..11248`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/composer.b7cc9913.js)。SHA-256：`36a7fb04543802ebe93aa942993385f1aab503e037987445a9a8b781369452ca`。

```javascript
function(t,e){var i=this;if(this.isAbleToSend)if(this.textLimit<0)a["a"].$emit("mvToast",{text:"不能超过".concat(this.limitLetter,"字")});else{var n=this.type,r=this.compose.trim();0===r.length&&(0===n&&this.$refs.photo.pics.length>0&&(r="分享图片"),1===n&&(r="转发微博"),2!==n&&4!==n||(r="图片评论")),new Promise((function(o){var s={};if(i.$route.query&&Object.assign(s,i.$route.query),Object.assign(s,{content:r}),i.visible&&Object.assign(s,{visible:i.visible}),e&&Object.assign(s,{captchaId:e,code:t}),i.dualPost&&Object.assign(s,{dualPost:Number(i.dualPost)}),1!==n&&2!==n&&4!==n||Object.assign(s,{mid:s.mid||s.id}),4===n&&Object.assign(s,{cid:s.cid||s.reply}),i.$refs.photo&&i.$refs.photo.pics.length){var c=i.$refs.photo.pics.filter((function(t){return t.id}));Object.assign(s,{picId:c.map((function(t){return t.id})).join(",")}),delete s.pids,c.length<i.$refs.photo.pics.length?a["a"].$emit("mvMsgbox",{title:"有图片上传失败，确认发布？",type:"confirm"},(function(){o(s),a["a"].$emit("mvMsgbox",!1)})):o(s)}else o(s)})).then((function(t){a["a"].$emit("mvToast",{type:"wait",text:"正在发送"}),i.$http.post(i.pubinfo.url,t).then((function(t){var e=t.data;e&&e.ok>0&&i.successCallback(e.data)})).catch((function(){a["a"].$emit("mvToast",!1)}))}))}}
```

## E49

移动微博点赞／取消点赞提交（不是评论赞函数） / like。[mobile-statusLite.573aed89.js:1:22616](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `22615..23322`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(){var t=this,e=this.liked,i=e?"api/attitudes/destroy":"api/attitudes/create";this.$http.post(i,{id:this.curWeiboData.id,attitude:"heart"}).then((function(i){if(i.data&&i.data.ok>0)if(e){if(t.liked=!1,t.curWeiboData.attitudes_count-=1,t.curWeiboData.liked=!1,t.curWeiboData.attitude&&t.curWeiboData.attitude.length>0)for(var a in t.curWeiboData.attitude)if(+t.config.uid===t.curWeiboData.attitude[a].user.id)return void t.curWeiboData.attitude.splice(a,1)}else i.data.data&&(t.liked=!0,t.curWeiboData.attitudes_count+=1,t.curWeiboData.attitude.unshift(i.data.data),t.curWeiboData.liked=!0);else i.data.msg&&s["a"].$emit("mvToast",{type:"error",text:i.data.msg})}),(function(t){throw new Error(t)}))}
```

## E50

移动可见范围与转发按钮 / showRt。[mobile-statusLite.573aed89.js:1:22404](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1)，offset `22403..22483`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/statusLite.573aed89.js)。SHA-256：`732d2dba02aa3816146e286f813a2cba98defdeb362ff037a140598e89d27830`。

```javascript
function(){return!(this.curWeiboData.visible&&this.curWeiboData.visible.type>0)}
```

## E51

移动搜索建议的请求与响应回调。[mobile-search.fb27c56b.js:1:9368](../../work/frontend_trace_2026-10-09/sources/mobile-search.fb27c56b.js#L1)，offset `9367..9847`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/search.fb27c56b.js)。SHA-256：`f1663d9927f2a6b38c2b3edf34e422f0d2af1242a3492208a33d62640698e138`。

```javascript
erid}}))})).catch((function(){t.cleanSearchSuggestions()})):this.$http.get("api/search/suggest",{params:{keyword:s}}).then((function(s){if(!(s.data.ok>0))throw new Error;var e=s.data.data;t.userSuggestions=e.users||[],t.keywordSuggestions=e.suggestion.map((function(t){return t.suggestion}))})).catch((function(){t.cleanSearchSuggestions()})))}),1e3),cleanKeyword:function(){this.keyword=""},cleanSearchSuggestions:function(){this.userSuggestions=[],this.keywordSuggestions=[],thi
```

## E52

桌面搜索建议 / getSearchData。[desktop-index-Xve1TSN5.js:772:90273](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772)，offset `5828093..5828394`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(n){this.$http.get("/ajax/side/search",{params:{q:n}}).then(r=>{if(r.data.ok>0){const o=r.data.data;o.hotquery&&o.hotquery.length>3?this.searchWordsRelateList=o.hotquery.slice(0,3):o.hotquery&&(this.searchWordsRelateList=o.hotquery),this.searchUserRelateList=o.users}}).catch(r=>{throw new Error(r)})}
```

## E53

移动通用列表下一页 URL 构造 / nextPageApi。[mobile-main.b53719c4.js:1:117334](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1)，offset `117333..117669`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/main.b53719c4.js)。SHA-256：`9738440d1e159a9524d56ac63a5f9c9e80a3dea686bd59323013daefb6dae0e8`。

```javascript
function(){var t=new URL("".concat(window.location.origin,"/").concat(this.cur_group.api));return this.cur_group.typeId?t.searchParams.set(this.cur_group.typeId,this[this.cur_group.typeId]):this.since_id?t.searchParams.set("since_id",this.since_id):this.page&&t.searchParams.set("page",this.page),"".concat(t.pathname).concat(t.search)}
```

## E54

移动推荐／趋势／自定义频道 URL 构造 / p。[mobile-main.b53719c4.js:1:31461](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1)，offset `31460..31694`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/main.b53719c4.js)。SHA-256：`9738440d1e159a9524d56ac63a5f9c9e80a3dea686bd59323013daefb6dae0e8`。

```javascript
function p(t){var e={type:1,name:t.name,gid:t.gid,api:"api/container/getIndex?containerid=".concat(t.gid,"&openApp=0")};return"trend"===t.type&&(e.api="api/feed/trendtop?containerid=".concat(t.gid)),"custom"===t.type&&(e.api=t.url),e}
```

## E55

桌面正文组件的初始 api 配置 / data。[desktop-index-Xve1TSN5.js:775:110164](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `6007776..6008024`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){return{api:"/ajax/statuses/show",data:{},curTab:"comment",curListData:{},feedLocale:"zh-CN",showRCL:!1,action:"create",followinged:!1,deleteWb:{status:!1,text:""},showBottom:!1,actLogData:{page:"detail"},curDetailWeiboData:{},mediaTagData:null}}
```

## E56

移动自定义分组 URL 构造 / f。[mobile-main.b53719c4.js:1:31695](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1)，offset `31694..31841`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/main.b53719c4.js)。SHA-256：`9738440d1e159a9524d56ac63a5f9c9e80a3dea686bd59323013daefb6dae0e8`。

```javascript
function f(t){return t.map((function(t){return u(u({},t),{},{type:1,name:t.name,gid:t.gid,api:"feed/group?gid=".concat(t.gid),typeId:"max_id"})}))}
```

## E57

移动消息离开页面清除未读轮询 / beforeRouteLeave。[mobile-msg.202b4a2a.js:1:688](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1)，offset `687..748`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-lite/js/msg.202b4a2a.js)。SHA-256：`224aee6da468edfadc0f15afa7bf7c337672ffc56772697d1e46e10b597eada1`。

```javascript
function(t,e,s){this.$store.dispatch("clearUnreadTimer"),s()}
```

## E58

桌面正文阅读量扩展，不是移动版展开长文 / getExtend。[desktop-index-Xve1TSN5.js:775:112763](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775)，offset `6010375..6010599`。

来源：[官方脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js)。SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

```javascript
(){this.$http.get("/ajax/statuses/extend",{params:{id:this.curDetailWeiboData.idstr}}).then(n=>{n.data&&n.data.ok&&(this.data=Object.assign({},this.data,{reads_count:n.data.reads_count}),this.curDetailWeiboData=this.data)})}
```

