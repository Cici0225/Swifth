# MIGRATION-64

batch64：顶栏原生方向继续（batch63 真机完全失败：
胶囊叠胶囊、长条纯黑底、大标题缺失文字重影）
+ 点赞取消排队。本地编译，未 commit/push。
IPA 46,343,097 字节（约 44.2MB）。

## 顶栏（官方+Gemini 对照落地）

只留三原生控件：第一行系统大标题（根视图声明、
滚动变小）、第二行长条胶囊 + 右侧圆钮整行
（safeAreaBar HStack，胶囊 flex、圆钮 48）。

1. 胶囊叠胶囊：系统分段控件自带玻璃胶囊，
   首页 capsuleUsesOwnStyle 不再外套玻璃壳；
   其余搜索胶囊内容无底只加一层玻璃。整行
   不塞背景、拆 GlassEffectContainer。
2. 纯黑底：撤 regularMaterial 全宽色带+横线。
   整带底材 thinMaterial + tint（深黑 0.32 /
   浅白 0.35），向上盖状态栏大标题区，底部
   0.82→1.0 渐隐 mask，allowsHitTesting false，
   Z 在控件之下；透明度随滚动进度 0-24pt
   渐入首屏通透；Reduce Transparency 回退纯色。
3. 大标题：navigationTitle 先于 safeAreaBar
   声明、toolbar visible；外壳不挂 scrollEdge
   （优先 automatic、一视图一边缘效果），soft
   只挂垂直内容容器不挂横向分页外壳，soft
   不用 hard 防双层叠黑；只登记激活页垂直
   滚动（既有 registrar）。
五模块一致，功能不变，旧版开关可回退。

## 点赞取消排队

防重入锁吞点按根因：isTogglingLike 期间
toggleLike 直接 return。改：点按立刻乐观翻转，
进行中记 pendingLikeTarget，当前请求落定后
串行补发到最终目标，连点只补最后一态；
无排队且失败才回滚+toast。收藏同理排队补发。

## 推送待补（本批不修）

推送连推四条、长按三项闪退视作待补功能，
本批不修、保持现状不扩大，台账标注待补。

## 验证

本地 xtool 编译通过（代理 200、copypng 垫片
在 PATH），警告既有。未验证待真机：五模块
大标题显示与收缩、胶囊单层、底材渐隐观感
深浅色、首屏通透渐入、点赞连点取消。
