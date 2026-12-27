# MIGRATION-73

batch73：话题/我的/搜索三页原生搜索栏
去掉外层胶囊壳，只留系统原生 UISearchBar
居中，三处动画一致。
本地编译通过，未 commit/push。
IPA 45,536,713 字节（约 43.4MB），
比 batch72（45,531,945）多 4,768 字节。

## 带数字清单

1. 重叠根源：FloatingModuleTopBar 对中间
   内容统一套 Capsule 填充（shellFill 0.45）
   + glassEffect(.regular.interactive())，
   而 batch72 的原生 UISearchBar 自带
   搜索框底，两层叠加成双层胶囊。
2. 顶栏新增 capsuleShell 开关（默认 true）：
   moduleTopBar 与 FloatingModuleTopBar
   透传；false 时中间内容只做屏宽 38%×44
   绝对居中占位，不加 Capsule 填充、
   不加 glassEffect。右圆钮玻璃圆不变，
   左汉字大字不变，系统 scrollEdge soft
   模糊不变。
3. 三页切到无壳档（capsuleShell: false）：
   话题（搜索话题）、我的（搜索设置）、
   搜索（搜索用户和信息），均为同一
   NativeTopBarSearchBar 组件，同一套
   系统动画：聚焦取消按钮滑入
   （setShowsCancelButton animated）、
   键盘弹出、系统清除钮，取消/提交
   退出反向收起。三处占位与逻辑
   （话题就地过滤、我的过滤设置、
   搜索提交进结果返回保留词）未动。
4. 原生框本体恢复系统框底：删
   searchTextField.backgroundColor = .clear
   一行，框底只剩 UISearchBar 自带一层；
   minimal 样式、透明栏体、subheadline
   字号保留。
5. 首页（推荐/关注）、RSS（全部/已读）
   分段胶囊仍 capsuleShell 默认 true，
   胶囊壳与下划线跟手未动。底栏、推送
   待补未动。
6. 改动行数（diff 对 batch72）：
   两文件合计删除 16 行、新增 42 行、
   净 +26 行（ShellTopBar -13/+38、
   272→297 行；HomePage -3/+4、
   1220→1221 行）。净增主因是
   centerContent 双分支与注释，
   无新增文件。

## 验证

本地 xtool 编译通过（代理 127.0.0.1:18080
返回 200，build73.log Build completed，
警告既有；沿用已生成工程，未改
project.yml，未 commit/push）。
IPA 已复制到
~/workspace/your_files/Swifth-batch73.ipa，
45,536,713 字节。
未验证待真机：三页搜索框是否只剩
系统一层框底、无双层重叠，38% 宽内
取消钮滑入是否拥挤，三处动画一致性，
深/浅色下原生框底观感。
