# MIGRATION-34（batch34 整批修 6 项）

本地编译出 IPA，未 commit、未 push。原生优先、统一层。

## 逐项根因/改动

1. **关注/屏蔽重叠与缺失**：吧页右上关注按钮在系统
   工具栏玻璃胶囊内再套 `.glass`，双层胶囊重叠；
   工具栏场景改 plain（系统胶囊即底），并加独立屏蔽
   工具栏项。微博话题/超话、知乎问题进话题页此前无
   关注/屏蔽入口，新增 `UnifiedTopicHeader`（标题截断、
   关注+屏蔽定宽 layoutPriority 不被挤出）：微博/X
   本地关注，知乎有 questionID 走真接口关注问题、
   无则本地，贴吧走吧关注真接口。详情话题卡知乎补
   关注钮（此前 EmptyView），长题 lineLimit+截断、
   按钮 fixedSize。屏蔽钮抽 `UnifiedTopicBlockButton`
   卡片/页头/工具栏共用。
2. **X 标签仍未看到**：标签此前只进详情话题卡，信息流
   卡片不露面；entities 解析只认 text 键、note 存在
   就丢 legacy、正文正则只认中英。改：卡片正文下横滑
   标签胶囊；entities 多键（text/tag/name）+cashtags、
   note/legacy 两路合并；正文正则扩 Unicode 字母数字
   （假名/韩文）；诊断日志 `[xtag]` 记 entities/合并
   计数与正文有 # 却 0 标签样本，开诊断后复制可查。
3. **贴吧进帖比例错乱**：嵌套 feed 内容列/卡片宽度按
   内容固有尺寸，导航/安全区变化后收缩拉伸。信息流
   内容列与卡片锁满宽（maxWidth .infinity），列宽恒定。
4. **设置归位**：同步四项挪「账号与数据」子页，
   自定义开屏图挪「外观」子页，设置根页不再堆两段；
   两项由「未接入」改真 NavigationLink。
5. **屏蔽该作者挪个人主页**：详情正文下屏蔽行删除
   （更多面板入口保留），统一作者页加屏蔽/取消按钮，
   知乎同步平台、其余本地，同步开关口径不变。
6. **多话题横滑/正文超话点进**：话题 TabView 在详情
   纵向 ScrollView 里只给高没给宽，分页区收缩错位、
   圆点压卡。锁满宽、圆点改卡下自绘行。正文话题/
   超话段带 `swifth-topic://` 链接，详情 onOpenURL
   拦截 push 话题流（带话题头），http 链接交系统。

## 编译

代理正常；Xcode slim 组件又消失，已从本地 xip 重装
恢复。xcodegen + xtool-beta dev build --ipa 成功
（exit 0），IPA `xtool/Swifth.ipa` 34,675,050 字节
（约 33.1MB）。首编 `.buttonStyle` 三元类型推断失败，
改分支样式后重编通过。

## 风险

- X 标签若服务端 entities 本身为空，靠正文 Unicode
  正则兜底；仍不见时开诊断日志看 [xtag] 样本定位。
- 知乎问题关注真接口未真机验证，失败如实提示。
- 作者页目前只有账号主页入口（阶段2 用户主页），
  屏蔽钮已在统一作者页，后续入口自动带上。
