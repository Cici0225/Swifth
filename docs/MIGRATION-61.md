# batch61 台账（2026-12-26）

未 commit/push。IPA 46,194,793 字节，本地 xtool
编译通过（代理 200；本批无新文件，xcodegen
不在 PATH 未跑、工程文件不变；copypng 垫片在
PATH）。警告为既有 + summaryArgument 弃用 2 条。
batch60 验收：1/3-7 成功，2 成功但提示夸张，
8 推送没反应，9 顶栏糟糕。

1. 底部 toast：UnifiedToastCenter 全局单行胶囊
   2.2 秒自动消失，壳层 overlay 浮底栏上方不
   拦截点按。13 处 .alert("提示") 大框全转
   toast（卡片/详情/评论/主页/话题/关注屏蔽/
   收藏库/RSS），点赞收藏乐观回滚、未登录提示
   同走 toast。确认型 alert（删除/签到/新建
   收藏夹）保留。
2. 微博取消点赞/取消收藏：主通道
   cancelLike/destoryFavorites 失败不再直接抛
   回滚——先核验 statuses/show 真状态
   （attitudes_status/favorited）已达目标即
   成功；补 XSRF 令牌（访问首页轮换 cookie，
   Hobo 公开实测）重试主通道；再走 m.weibo.cn
   api/attitudes|favorites create|destroy（带
   st）回退；最后核验，仍未达才抛人话提示。
   点赞/收藏正向同通道同核验。
3. 推送没反应三病因修：①重排串行化，开关/
   改时间/启动/后台并发重排不再互相
   removePending 删对方预定；②抓不到内容也
   预定平台简报占位（同 identifier 后到真帖
   覆盖），定时间必有预定；③近时点（60 秒内）
   不再跳过到次日。设置页自检：已预定条数、
   下次推送时间、通知权限、后台刷新；排完
   回报已预定条数与下次时间。
4. 五模块顶栏底换个人主页顶栏材质：硬边缘
   regularMaterial 模糊色带+下沿 1pt 横线，
   颜色随页面底色深浅自适应，胶囊/圆钮玻璃
   浮带上（撤 tint 底衬）；色带高绑定收缩
   进度插值（展开 120 罩到胶囊下沿+8，合并
   60 只罩一行+8），向上延伸 80 盖状态栏时钟
   区，胶囊收缩色带同步缩、固定距离不多盖。
   撤 batch60 整条渐变罩，顶边 scrollEdge
   全回 .soft（.hard 色带恒定全高不收窄是
   糟糕根因），内层容器同回 .soft。
5. 取消进详情：根因 busy 时 Button .disabled
   不吃点按、穿透整卡 onTapGesture。去
   disabled（防重入靠模型 guard），按钮恒
   拦截+zIndex；热区固定高 44 不随状态/计数
   变，动画只作用图标 symbolEffect，容器不
   缩放；feedIdentity 稳定 id 原有。
6. 取色跟随系统（方案1）：palette 存源平均色，
   按系统深浅解析——黑夜底色亮度封顶 0.16
   （取到白色压回深灰、只留色相），白天保底
   0.72；详情/主页/话题页以系统 scheme 解析
   后再定整页 scheme，关注钮 tint/笔记 sheet
   同口径；黑夜模糊底图不透明度 0.22→0.12、
   黑罩加深 0.25/0.40/0.55 防亮图带白。

未验证：全部待真机。重点：toast 位置与底栏
关系、微博取消真接口三通道、推送定近时点
到点响与自检数字、顶栏色带收缩同步与深浅
观感、取消不再进详情、白图黑夜详情不变白。
