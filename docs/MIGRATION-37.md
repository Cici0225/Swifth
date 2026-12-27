# MIGRATION-37（补缺口：贴吧/知乎主页 + 私信 + X 标签区）

本地编译出 IPA，未 commit、未 push。原生优先、统一层、
底栏常驻（个人空间/联系人列表不变）。

## 逐项改动

1. **贴吧作者资料/发布/联系人**：Core 本有
   `userProfile/userThreads/userRelationships` 未暴露。
   新增边界模型 `TiebaAuthorProfile`，协议→Live 引擎→
   Provider `authorProfileInfo/authorFeedPage/contacts`
   贯通，统一作者页统计/发布流/关注粉丝列表真数据，
   分页走页码游标。
2. **知乎作者资料/发布/联系人**：Core 本有 `people`
   （members/{token}）与 `memberContentURL` 未暴露；
   联系人补网页端点 members/{token}/followees|followers。
   新增 `ZhihuAuthorProfile`，协议→Live→Provider 贯通；
   发布流为回答列表（sort_by=created，分页游标
   paging.next），统计发布数=回答+文章。
3. **私信真接口**（统一协议 `sendDirectMessage`，
   主页私信页加「发送」钮，登录校验、成功清草稿、
   失败如实提示，草稿仍可存本机）：
   - 微博：POST m.weibo.cn/api/chat/send
     （uid+content+st，st 先取 /api/config，ok!=1 抛错）。
   - 知乎：POST www.zhihu.com/api/v4/messages
     （type=text、content、receiver_hash=对方用户 id）。
   - X：POST x.com/i/api/1.1/dm/new2.json
     （conversation_id 双方 id 升序拼接、request_id 防重）。
   - 贴吧：私信走 IM 长连接/protobuf 协议，无简单
     网页端点，如实不支持（发送钮禁用、说明文案），
     只保留本地草稿，不冒充发送。
4. **X 标签区补回关注页**：顺序微博话题/贴吧/知乎
   问题/X 标签，本地关注口径同微博话题（平台无
   列表接口），点按进 X 标签搜索流带话题头；
   存储名已带 # 不重复加。

## 编译

代理 127.0.0.1:18080 在位，Xcode slim 组件在位；
xcodegen + xtool-beta dev build --ipa 成功（exit 0），
IPA `xtool/Swifth.ipa` 36,306,768 字节（约 34.6MB）。

## 缺口/风险

- 贴吧私信无接口（IM 长连接），只有入口+草稿。
- 微博/知乎/X 私信端点为网页端点，未真机验证；
  X 正在迁加密 Chat，旧 dm/new2 可能被关，失败
  如实报错不假成功。微博私信依赖 m.weibo.cn 会话
  与 st 令牌，会话过期会报错。
- 知乎作者发布只含回答（不含文章/想法分页合并）；
  联系人/资料/发布均未真机验证。
- 贴吧作者资料需 userID，个别入口只有 portrait 时
  资料可能加载失败并如实标注。
