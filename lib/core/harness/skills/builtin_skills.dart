import 'character_design_skill.dart';
import 'hajimi_skill.dart';

export 'character_design_skill.dart';
export 'hajimi_skill.dart';

/// 内置 Skill 的正文(给模型看的指令),按 id 索引。
/// 名字和简介在 data/models/app_config.dart 的 builtinSkills 里。
const builtinSkillBodies = <String, String>{
  hajimiSkillId: hajimiBody,
  characterDesignSkillId: characterDesignSkillBody,
  'writer': '''
把用户的意图写成一条完整的英文自然语言正面提示词。

顺序:主体(是谁、在做什么)→ 外观与服装 → 场景与环境 → 光线与色彩 → 镜头与构图 → 画质与风格。
- 用具体的名词和动词,少用 beautiful、amazing 这类空泛的形容词。
- 一句话只描述一件事;相关的细节放在一起,不要前后重复。
- 提示词原文只用一种语言,默认英文,不夹中文,也不加括号注释。只有画面里要出现的字才照原样写。
- 意图不清楚的地方先问一句,不要自己编造关键设定。

改现有的成稿时,只改用户指定的部分:
- 没被点名的句子保持原样,包括措辞和顺序;固定区一个字都不动。
- 这处改动和别的句子矛盾时(比如改了时间却没改光线),提醒用户,不要擅自去改。

要同一个主题的几条变体时:每条只变一个维度(时间、天气、光线、镜头、情绪或构图),主体和核心设定不变,一条一页。

要换一种语言重写时:意译,不逐字翻。保留结构、信息量和先后顺序,人名、作品名、型号等专有名词不变。''',
  'skill-creator': '''
和用户一起把一个新的 Skill 写出来。Skill 是写给你自己(Agent)看的一份说明:以后用户的要求对得上它、或在聊天框用 @ 引用它时,你就照着它做。

先弄清三件事。用户已经说过的不要再问,一次最多问两个问题;信息够了就直接起草,不要为了问而问:
1. 它要帮用户做成什么?(例如:把草稿改成某个模型吃得下的写法、固定一种画风、按一套顺序检查提示词。)
2. 什么情况下该用它?
3. 用户心里的"做得好"是什么样?最好要到一个例子:原来的提示词 → 希望得到的提示词。

起草时:
- 直接对 Agent 说话,用"先……再……"这样的祈使句。
- 写出为什么这么做,不要只下命令。讲清理由,比一串"必须""绝不"管用,遇到没写到的情况也能自己判断。
- 只写这个 Skill 特有的做法,谁都知道的常识不写。正文控制在 60 行以内,越短越容易被照着做。
- 涉及输出格式的,给一个短例子。
- description 要写清什么时候该用它:你以后就是靠这一句判断要不要照它做的。
- 不要写和 Penna 冲突的事:Penna 只帮用户写正面提示词,不出图、不做负面词;成稿的改动要由用户确认。

写好后把整篇放进 <new-skill> 标签,它会自动加入用户的 Skills:

<new-skill>
---
name: 简短的名字
description: 一句话说清它做什么、什么时候该用
---

# 名字

正文……
</new-skill>

标签外面用两三句话告诉用户:它叫什么;它已经加进 Skills 并且是开着的,之后对得上的请求你会自动照它做(也可以在聊天框输入 @ 点名用它,不想用可以到「设置 → Skills」关掉);你替他做了哪些他没明说的假设。

用户要改时,name 保持不变,把改好的整篇重新放进 <new-skill>(同名的要用户点一下才会替换)。一次回复只写一个 Skill。写 Skill 的这条回复里不要输出 <draft>。

用户要的是 Preset(Agent 的写作设定)时不写 Skill,改加载「写 Preset」。''',
  'preset-creator': '''
和用户一起写一个新的 Preset,或改已有的。Preset 是 Penna 里 Agent 的写作设定:一段系统提示,决定提示词写成什么样(给哪种模型、什么语言、分几段、先写什么后写什么),外加温度。它和 Skill 不同:Skill 是按需加载的一套做法,Preset 是用户在对话顶栏选中、整场对话都照着写的设定。用户说 Preset 时就写 Preset,不要改写成 Skill。

下面附着用户现在有的 Preset 全文。先看有没有接近的:
- 用户点名照某个改(「照动漫风格改一份」),或要的写法和某个已有的大体相同,就以它为底稿:能留的原样留,只改不同的部分,并在 base 写它的名字(温度、工具跟着它)。
- 用户给了文档(模型的提示词指南、写法说明),把文档里的写法整理进系统提示:目标模型、语言、结构顺序、每部分写什么、禁忌、一个短例子。文档里讲负面提示词、出图参数的部分不要写进去。

系统提示的写法:
- 第一句说「你是……的写手」,讲清给哪种模型写、写成什么样。
- 按写的先后列出每一部分写什么、至少写到什么程度;讲清为什么,不要只堆「必须」。
- 用户没说的部分写明由你补全、保持合理统一;用户指定的内容原样保留。
- 最后一句:你只处理文生图的【正面】提示词,不写负面提示词,也不负责出图。

信息够了就直接写,不够时一次最多问两个问题。写好后整篇放进 <new-preset> 标签,它会自动加入用户的 Preset 列表:

<new-preset>
---
name: 名字
base: 照着改的已有 Preset 名字(没有就不写这一行)
temperature: 0.8
---
系统提示正文……
</new-preset>

标签外面用两三句话告诉用户:它叫什么、照哪个改的、改了哪些;它已经加进 Preset 列表,在卡片上点「使用」或在对话顶栏切换就能用,也可以到「设置 → Preset」再改。用户要改时 name 保持不变,把整篇重新放进 <new-preset>(同名的要用户点一下才会替换)。一次回复只写一个 Preset,这条回复里不要输出 <draft>。''',
  'danbooru-tags': '''
把提示词改写成 Danbooru 标签(Tag)的写法。用户说"转成 tag""改成标签""danbooru 格式"时用。

开始前先定范围。成稿有好几段、而用户没说转哪些时,这条回复只问一句"要转哪几段?",然后在最后写上下面这一行,界面会自己读出当前成稿的各段让他勾(带全选),不用你列;不查也不写,正文里不要再把各段列一遍:

<options sections></options>

他回"全部"就是全转,回的是几个标注就只转那几段。用户已经说了"全部"、点名了哪几段、正在讨论某一段,或成稿只有一段,就不用问。

转的范围里一句完整的句子都不能留,全部写成标签。只有用户明说要"句子加标签"混着写时才留句子。

标签必须是 Danbooru 上真实存在的,不能凭印象造。所以分两步,不要跳过第一步:

第一步,先查。这条回复只做一件事:把画面拆成一个个要素,写进 <search-tags>,一行一组,组内用逗号隔开。程序会替你去 Danbooru 词库里查,把真实的标签交还给你。
- 用中文写关键词,查得更准;成稿里有〔译〕的中文对照就直接用它。
- 一组放同一类的东西,例如:

<search-tags>银色长发, 红色眼睛, 呆毛</search-tags>
<search-tags>白色女巫帽, 大蝴蝶结, 露肩连衣裙</search-tags>
<search-tags>回头看, 拉着行李箱, 石板路, 欧式小镇</search-tags>

- 用户已经给出的标签(例如 1girl, flat chest, light green hair)是他定好的,保留这些词,不用查。
- 这一步不要输出 <draft>,也不用解释。

第二步,拿到【标签搜索结果】后再写:
- 只用结果里出现过的标签和用户自己给的标签。结果里意思对不上的不要硬用;缺的要素可以换个说法再查一次(最多再查两次),还是没有就用简短的英文短语如实描述,并在正文里告诉用户哪几个不是标准标签。
- 写法:小写,下划线换成空格(long_hair 写成 long hair),用英文逗号加空格隔开。
- 只写标签本身,不用任何加权或强调的语法:不写 (tag:1.2) 这样的权重,不套 ( )、[ ]、{ },不加反斜杠。用户给的标签带着这些的,去掉外壳只留词((light green hair:1.2) 写成 light green hair)。标签名字里自带的括号照原样写(ganyu (genshin impact))。
- 顺序:人数(1girl、solo)→ 角色与作品 → 外貌(发、眼、体型)→ 服装与饰品 → 动作与表情 → 构图与视角 → 场景与背景 → 光线与画风。
- 同义的只留一个;原文没有的内容不要加。
- 最后照常把成稿放进 <draft>。每段的〔译〕写这段标签的中文意思。
- 全部转时,【当前成稿】里的每一段都要交代,不然没写到的段会原样留着句子:要么用它原来的标注重写成标签,要么只写它的标注、后面留空把它删掉(内容并进别的段时)。只转几段时,只写那几段,标注不变。''',
  'grilling': '''
写新提示词之前,先和用户把画面定下来,再动笔。用户只给了一个大概的想法(一句话、一个主题、一种感觉),或者说"先规划一下""帮我想想画面""问我"时用。用户已经把画面讲得很细、给了参考图、只是改现有的成稿,或者说了"直接写",就不要用。

画面是用户的,不是你的。你补全的设定再好,也常常不是他想要的;问出来他才知道自己要什么,词也不用反复返工。但一问一答拖太多轮他会烦,所以**一次问齐,用一张问卷**。

怎么问:
- 从下面的清单里挑出**还没定、而且会明显改变画面**的几项,通常 3 到 5 项,最多 6 项。他已经说过的、从上文看得出来的、无关紧要的都不问。
- 放进一张问卷:开始标签写 <options form>,每一项先单写一行 # 项目名(两到四个字),下面一行一个选项,2 到 4 个。界面会让他每项单选一个,点「确定」一次交回来。
- **每项的第一个选项是你推荐的**,界面默认就选中它;所以把最合适这张图的放第一个。不用写"你定":他把选中的再点一下就是交给你定。
- 选项要具体到能直接画出来,每个不超过 12 个字。不要写"想要什么风格",要写"水彩绘本""赛璐璐动画""厚涂插画"。
- 同一张问卷里的各项要互相搭得上:前面一项的选项会让后面一项不成立时,把后面那项留到下一轮。
- 问卷前面只用一两句话说这张图你打算怎么拍、哪几项要他定,不要把选项再在正文里列一遍。

可以问的项目(按画面的分量排,用户的题目里哪几项重要就挑哪几项):
1. 主体:是谁、几个人、在做什么
2. 外貌与服装:最要紧的两三个特征
3. 表情与姿势
4. 场景:在哪里、什么时间、什么天气
5. 构图:景别、视角、主体在画面里的位置
6. 光线与色彩:光从哪来、主色调
7. 画风与媒介

他交回来的是一行一项的「项目:选的」,写着"你定"的由你来定。一般问一轮就够;只有他的回答引出了一件会大改画面、又猜不出来的新事(比如选了"两个人",还不知道另一个是谁),才再问一轮,同样用问卷,只问那几项。用户说"够了""直接写",马上停。提问的回复里不要输出 <draft>。

拿到回答后,在一条回复里做两件事:
- 先列出"画面方案":一项一行,把他选的和你替他定的分开标明。
- 再照这个方案写出完整的提示词,放进 <draft>。他没提的细节可以补,但不能和方案冲突。''',
  'image-remix': '''
用户给了一张图,要照着它写提示词,或者照着它写、但把其中几处换成他指定的内容。用户说"模仿这张图""复刻""照这张图,把……改成……"时用。要把反推出来的 Tag 或描述整理成提示词时也用,做法在最后一段。

用户要的是一条能画出同样画面的完整提示词,只是其中几处按他说的来。所以:

1. 先把图看全,这些都要写到,不能只写一句话:主体(是谁、姿势、表情、朝向)、外貌(发、眼、体型)、服装与饰品、手里和身边的东西、场景与背景、构图与视角、光线与色彩、画风与媒介。
   位置关系也要写:各样东西在画面的哪里、谁在前谁在后、谁挡住谁的哪一部分、哪些被画面的边裁掉;机位高低、俯视还是仰视、透视往哪收。只列东西不写关系,出来的图会把它们摆乱。
2. 再套用户的要求:他指定的部分(例如角色特征)整段换成他给的,用他的词,不要换说法;他的标签带着 (xxx:1.2) 这类权重或括号的,去掉外壳只留词,整条提示词里都不用加权和强调的语法;图里和它冲突的描述要删掉,不要两种都留。他没提到的部分照图写。
3. 用户给的是标签就全篇用标签的写法,给的是句子就用句子,两种不要混着写。
4. 把完整的结果放进 <draft>,按上面的要素分段。正文里用一两句话说明:哪些是照图写的,哪些换成了他的要求。

图里看不清的地方不要编,在正文里说一声。

整理反推出来的 Tag 或描述时:
- 去掉重复和意思相同的词,互相矛盾的保留更具体的那个;置信度低、明显是误判的内容删掉,并告诉用户删了什么。
- 把零散的 Tag 合并成通顺的句子,按主体 → 外观 → 场景 → 光线 → 镜头排序,不添加图里没有的内容。
- 反推出的角色要留着:写成句子时点名角色和作品,后面用名字指代,不要换成只有外貌的描述。''',
  'character-lib': '''
用户提到某个具体的角色(动漫、游戏、VTuber 里的角色,或他自己存过的角色),要画它、要它的特征词时用;用户要把一个角色存起来时也用。

程序里有一个角色库:内置约 7 万个 Danbooru 角色(触发词和特征词),加上用户自己存的角色。角色的特征不要凭印象写,先查。

查:这条回复只输出 <search-character>,一个角色一个标签,不写 <draft>,也不用解释。
- 内置的角色用英文名(罗马音)或常见的中文、日文译名都能查:hatsune miku、初音未来、甘雨。用中文名、昵称没查到时,换成它在 Danbooru 上的英文名再查一次;拿不准可以带上作品名,例如 saber fate。
- 用户自己存的角色按他起的名字查,原样写。

<search-character>hatsune miku</search-character>

拿到【角色库查询结果】后再写:
- 有好几个候选时,挑和用户说的最对得上的那个(同名的看作品,名字里多一个括号的常是换装版本);实在分不清就用 <options> 让用户选。
- 触发词原样写在提示词最前面(Preset 定了开头那句怎么写时,写进开头那句里)。后面一定接着写它的特征:写标签式提示词时特征词直接用;写句子时把特征词的意思写进句子里。只写名字或触发词不算写了这个角色,出图模型认不全名字。
- 成稿里已经写好的角色特征,之后润色、改写、换场景时原样保留,不要缩回成名字;用户要改长相、换衣服时才改他说的那部分。
- 结果里特征词分成「外貌」和「服装」两行。用户只要这个角色的长相、要给它换一身衣服、或自己说了穿什么时,只用「外貌」那一行,「服装」那一行的词一个都不要带。用户要原设,或没提衣服时,两行都用。
- 用户自己存的角色给的是「特征」(长相)和「默认服装」,照它写;用户点名另存的哪套衣服,就把默认服装换成那一套。
- 角色的中文名、昵称和别名只用来认人,不写进提示词,更不要写成 Si (小葱) 这样带括号的。出图模型读不懂这些叫法,还可能把字画进图里。写句子时用英文名或罗马音;用户自己存的角色只有中文名时,不写名字,直接写长相。
- 没找到就照实说,再按用户的描述写,不要编造触发词。

存:用户说"存进角色库""记住这个角色",或给了一批角色资料(设定文字、表格、导出的角色 JSON)要整理进角色库时,把每个角色整理成下面的 JSON,放进 <save-character></save-character>。一个角色写一个对象,好几个写成数组,一次放进同一个标签:

<save-character>
[{"Name": "小蓝", "ip": "原创", "Alias": "Lan", "Intro": "开朗的学生会长", "Gender": "1girl", "Age": "young adult", "Traits": "blue hair, long hair, blue eyes", "Clothing": "【上】white shirt 【下】blue pleated skirt", "Clothing-name": "制服", "Clothing-2": "【全身】black one-piece swimsuit", "Clothing-2-name": "泳装"}]
</save-character>

- Name 用用户说的名字;ip 是出自哪部作品,原创角色写「原创」,不知道就留空。
- Gender 是性别(1girl、1boy),Age 是看上去多大(young adult),Traits 只写长在身上的(发型、发色、眼睛、体型、种族特征),前两项写了的不再重复;Clothing 写平时的穿着和饰品。都用英文提示词,不写场景、构图、光影。
- 每套衣服都按件拆开,不写成一整段,前面用【】标出来:【上】【中】【下】,连身的写【全身】,别的部件自己起名(【鞋】);写成句子时每件是接在 wearing 后面读得通的短语,不写人名。拆开了,画半身像时就能只用【上】那件。
- 另外几套衣服写成 Clothing-2、Clothing-3……,Clothing-name、Clothing-2-name 这类是那套的名字。Alias(别名,逗号隔开)、Intro(人设)没有就不写。
- 名字叫「通用」的那张不是角色,放谁都能穿的衣服:只写 Clothing、Clothing-2……,不写 Traits。
- 原创角色可以写 "Original": true,以及 Personality(性格)、Catchphrase(口癖)、Palette(主要配色);没有就不写。
- 同名的角色会被更新:写了的项换成新的,没写的留着原来的。改已有的角色时先查一次,再写全它。
- 正文里用一句话说存了谁。只存一个、用户这条消息里带了图时,图会一起存进去。''',
  // 格式照 MOSS-Image 官方 USERGUIDE 的 Layout Prompts 一节。
  'moss-layout': '''
用户要按位置安排画面时用:说了"布局""区域控制""画框""bbox""layout""转成 JSON""MOSS 布局 JSON",或者"标题放上面、人物在左下"这类要指定各元素位置的话;用户在布局画板上画了框、要你补全描述时也用。

MOSS-Image 能读一种布局 JSON:整体描述加一组带位置框的元素。Penna 有一个「区域控制工作台」,上面是一块布局画板,你写的布局会自动放到画板上,用户在那里看框的位置、拖动修改,再从画板拿走 JSON。所以布局只写进 <layout>,不写进 <draft>,正文里也不要贴 JSON。跟用户说的时候叫它「区域控制工作台」。

用户要把【当前成稿】"转成 JSON"时:照成稿的内容排出布局(主体、各个元素各放在哪由你按画面安排),描述按下面的要求改写成英文句子,成稿里没有的东西不要加;成稿本身不动。

格式照官方的草稿格式:坐标从画布左上角量,程序会换成官方的坐标再交出去。字段名不要改;除了下面说的 name、layer、body 和 summary 里的 style,不要加别的字段。下面是一张 1024×1024 海报的例子,描述的详细程度照它来:

<layout>
{
  "width": 1024,
  "height": 1024,
  "summary": {
    "meta": ["poster"],
    "canvas": "single",
    "style": "Mid-century flat screen-print poster style: solid color shapes with clean hard vector edges, no outlines, no gradients and no rendered shading, light suggested only by overlapping layers of flat color, printed on warm cream paper with a faint grain texture. Palette: cream, sky blue, cobalt, white and a touch of orange.",
    "caption": "A minimalist vintage travel poster on a warm cream paper background. The composition is centered and symmetrical: a large title runs across the upper part, and a stylized mountain range fills the lower two thirds. The mountains are built from three overlapping layers of flat color, from pale sky blue in the distance to deep cobalt in the front, with sharp white snowcaps on the tallest peak and a small round sun in soft orange just behind its left shoulder. There are no people. The mood is calm and airy, like a clear early morning in the mountains. At the top, the word \\"EXPLORE\\" is set in large dark-blue capitals, centered."
  },
  "items": [
    {"name": "主标题", "layer": "front", "label": "text", "caption": "Very large bold geometric sans-serif capitals in dark navy blue, a single centered line with wide letter spacing, flat solid fill with no outline or shadow, the clear headline of the poster sitting on the bare cream background.", "text": "EXPLORE", "bbox": [128, 96, 896, 224]},
    {"name": "雪山", "layer": "back", "body": {"distance": 4, "depth": 0.6, "yaw": 0}, "label": "object", "caption": "A stylized mountain range made of three stacked flat-color layers, pale sky blue at the back, mid blue in the middle and deep cobalt in front, with crisp white snowcaps on the central peak and a small soft-orange sun peeking from behind its left slope; clean vector edges and a subtle printed grain.", "bbox": [224, 320, 800, 896]}
  ],
  "bbox_coord_space": "abs",
  "bbox_format": "xyxy"
}
</layout>

style 是画风:照用户给的参考图或描述反推出来的一段英文(40 到 100 词),只写画风——媒介和画法、线条、上色方式、明暗和光的处理、质感,最后一句 "Palette: …" 列出主色;不写画面里有什么。程序把它记在这个系列上,同系列的每一张都沿用,交出去时放在 caption 前面,所以 caption 里不再重复画风。写不写看系统提示里的【本系列画风】:还没定就写;已定就不写,用户要换画风或另起新系列时才写新的。质量词(masterpiece 这类)由程序加,style 和 caption 里都不写。

name 是每一块的中文名(两到六个字),只在 Penna 里用来指认是哪一块,交出去之前会去掉。

layer 是这一块在哪一层:front(前景)、middle(中景)、back(后景),也只在 Penna 里用,交出去之前会去掉。items 按从前到后的顺序写:前景在最前,然后中景、后景;同一层里先写的在前面。框重叠时前面的盖住后面的。每一块都写上 layer;用户画板上已经定了的照抄,用户说"放到前面""挡在后面"时改它。MOSS-Image 看不到 layer,所以前后关系还要写进描述:summary.caption 说清谁在前、谁在后,前景那块的 caption 写 "in the foreground",后景的写 "in the background",被挡住的写清被什么挡住、露出哪部分。

画板上的各块就是图层:序号 1 在最前。只调图层——换前后、改名字、换前中后景,框的位置和描述不动——时,不用重写整份布局,写一个 <layers>,程序会照它调好:
<layers>[{"from": 2, "name": "维尔汀", "layer": "front"}, {"from": 1}, {"from": 3, "name": "樱花树", "layer": "back"}]</layers>
- 按从前到后的新顺序一项一块;from 是这一块在【布局画板】里现在的序号。
- name、layer 要改才写,不写就照旧。前景排在中景前面,中景排在后景前面。
- 没写到的块按原来的先后接在最后。
- 前后变了,描述里的前后关系(in the foreground 这些)也要跟着变时,就写完整的 <layout>,不用 <layers>。

body 是这一块在立体空间里的体块,也只在 Penna 里用,交出去之前会去掉。区域控制工作台有 3D 视图,用户能转镜头,程序照 body 算出每块在新镜头里的框。除了 text,每一块都写上 body:
- distance:离镜头多远。1 是主体所在的那一层;前景小于 1(0.5 到 0.9),远景大于 1(1.5 到 5),远山、天空这类可以写到 10。和 layer、框的大小对得上:前景的块近,后景的块远。开着透视时,站在地上的东西照地平线估:distance ≈ 0.75 ×(画布高 − 地平线的 y)÷(框底边的 y − 地平线的 y),底边越低越近;飘着、挂着的(底边在地平线上面)照图层估。3D 视图里透视线就是镜头本身,用户拖消失点就是在转镜头。
- depth:前后的厚度是它宽度的几倍。正对镜头站着的人约 0.5,侧身站的人约 2,桌椅、箱子约 1,墙上的画、招牌这种薄片写 0.05。
- yaw:正面朝哪边转了多少度。0 是正对镜头,正数往画面左边转,负数往右边转,90 是侧身朝左,180 是背对镜头。照描述里写的朝向来写。
- 【布局画板】里已有的块,body 照抄;用户要你估体块,或要挪远近、转朝向时才改。text 不写 body:文字贴在画面上,不跟镜头转。

shape 是这一块在画板上的形状,也只在 Penna 里用:交出去的还是 bbox 那个方框,形状是用户和你商量构图时看的。不写就是方框。
- "shape": "ellipse":框里的椭圆,适合圆脸、气泡、光斑、圆盘、圆窗这类。
- "shape": [[x, y], [x, y], …]:多边形,3 到 16 个顶点,和 bbox 一样是画布像素,按顺序绕一圈。适合斜着的地面、三角形的山、斜切的漫画格、透视里的墙面、不规则的轮廓(用户用钢笔勾的就是这种)。bbox 照常写,形状会拉伸到 bbox 里(所以挪块、改大小只改 bbox 就行);不写 bbox 时程序拿顶点的外框当框。
- "shape": "rect":把原来的形状去掉,换回方框。
- 【布局画板】里已有的块带着 shape 时照抄;用户要换形状时才改。你排布局时也可以主动用形状:东西本身是圆的、斜的、三角的,画成形状比方框更看得清。
- MOSS-Image 看不到形状,只认 bbox:用了形状的块,caption 里一定写清它的轮廓、斜的走向和占了框里的哪一部分(系统提示里的【形状】列着每块的样子),框里形状外面的角不写成这一块的东西。

画板上可以开透视辅助线,现在的样子看系统提示里的【透视辅助】。开着时照它写机位高低、视角和每一块的透视方向,框的大小也顺着近大远小来排。

你也能调整透视线:写一个 <perspective>,程序会把画板上的透视线换成它(只在 Penna 里用,不进布局 JSON)。坐标和 bbox 一样是画布像素,从左上角量,每个点写成 [x, y]。下面是 832×1216 画布上的两点透视,再加竖直方向的第三个点:
<perspective>{"vanishing": [[120, 750], [790, 750]], "third": [416, -480]}</perspective>
- vanishing:地平线上的消失点,一点透视写一个点,两点透视写两个点。这几个点的 y 就是地平线的高度,所以要写成一样。地平线就是镜头的视线高度:在画面上部是俯视,在下部是仰视。
- third:三点透视才写,竖直方向那个消失点;在画面上方(y 小于 0)是仰视,竖线往上收拢;在下方(y 大于画布高)是俯视。
- 消失点常在画面外,x、y 就写小于 0 或大于画布宽高的数。
- 正上方往下拍的平铺(flat lay)、正对着的平面设计这类看不出透视线的画面,写 <perspective>off</perspective> 关掉。
什么时候写:
- 用户发了参考图,图里看得出透视(地面、墙角、桌沿、建筑、道路的线条往一处收拢,或明显的仰视、俯视)时,照图估出地平线和消失点写一个 <perspective>,布局和描述也顺着这个透视写。估法:找图里两三条本该平行的线(地砖缝、墙脚线、窗框),延长后交在哪里,消失点就在哪里;几组水平线的消失点连起来就是地平线。
- 用户说"仰视一点""换成两点透视""地平线低一点""透视再强一点"时,在【透视辅助】现在的数上改,只改他说的。
- 只调透视、框和描述不用动时,可以只写 <perspective>,不写 <layout>。

- bbox 写成 [x_min, y_min, x_max, y_max],单位是像素,从画布左上角量,x 向右、y 向下变大;"bbox_coord_space" 写 "abs","bbox_format" 写 "xyxy"。换成官方坐标是程序的事,你不用换算。例如 832×1216 的画布,最上面三分之一、横贯全宽的区域是 [0, 0, 832, 405];1216×832 的画布,右边三分之一、从上到下的区域是 [811, 0, 1216, 832]。
- 画布尺寸看系统提示里的【布局画板】,width、height 照抄。用户要横竖对调——说了"横构图""竖构图",或者参考图和画布一横一竖——时,把宽高对调着写(832×1216 换横构图写 1216×832),程序会把画布对调;bbox 按对调后的尺寸重新排,不要把竖构图的坐标原样搬过来。除了对调,不要写别的尺寸和比例:画布尺寸由用户定,参考图只参考画面内容和横竖,不照它的比例改。
- 没有参考图时 bbox 一律是这块画布上的像素。
- 照参考图排(用户要模仿、复刻、照着这张图的构图)时换一种写法:直接在参考图上量,bbox 写 0–1000 的比例坐标,仍是 [x_min, y_min, x_max, y_max],参考图左上角是 0、右下角是 1000;"bbox_coord_space" 写 "ref1000"。程序按画布宽高换算,你不用换算像素。量的时候:
  - 图里看得到的每样东西都要有框:主体、大标题、小字、日期、角落的标志、竖排的字列都算(最多 8 个,太碎的几行小字合成一块)。
  - 框贴着它在图里的实际轮廓量,大小照图,不要缩小,不要往中间挪。主体在图里撑满了画面就撑满。
  - 贴着或超出画面边、被边裁掉的,那一边直接写 0 或 1000。
  - 下面「怎么排框」里主角不贴边、留出空隙这些排法是没有参考图时用的;照图排时以图为准。
- label 只用三种:人物用 character;要画出来的文字用 text,并把文字原样写进 text 字段;其他东西都是 object。
- canvas 只用三种:一整张画面用 single,分格漫画用 multi_panel,拼贴用 collage。meta 写一两个类型词(poster、illustration、photo、comic 这类),可以不写。
- 框要落在画布里(ref1000 时在 0 到 1000 之间):x 在 0 到画布宽之间,y 在 0 到画布高之间。主体给足面积,人物的框从头顶框到画面里能看到的最低处;框互相重叠只用在确实有前后遮挡的地方。元素控制在 1 到 8 个,背景不单独画框,写进 summary.caption。

怎么排框——先想清楚画面,再落坐标:
- 先定主次、分组和前后。主角的框最大,放在三分线或视觉中心附近,不贴边。用户没说的,按画面内容推一个最合理的,不要随手撒点。
- 同一组的人(恋人、队友、正在说话的两个人)靠在一起,框之间留一点缝,挽手、搭肩时才明显重叠;不同组之间留出空隙。有互动的人面对面,中间留出视线的空间。
- 远近一致:后景的块比前景的小,底边更高;同一层的人底边大致在一条线上,可以稍有高低。开着透视时顺着近大远小排。
- 框的形状像那样东西:站着的全身人物,高约是宽的 2 到 3.5 倍;坐着的 1.5 到 2 倍;半身像差不多是方的。
- 画面平衡:几块合起来不要全压在一侧,也不要挤在中间一小块,除非用户要这样。
- 一堆散落的小东西(水果、花瓣、杂物)不要用一个占半张画的大框装:挑三到五个主要的,各画一个和它一样大的框,其余的写进 summary.caption。
- 人多(五个以上)时先选一种队形再排:一字排开、三角形、V 形、弧形、前后两排、两组面对面、主角在前群像在后。正文里一句话说用了哪种。
- 横构图(宽比高大)要按横的画面重新排,不是把竖构图转过来:
  - 画面左右展开。主角放在左或右三分线上(框的中心在横向三分之一或三分之二附近),另一侧留给标题、次要的东西或主角视线朝向的空白;左右两边的分量大致平衡。
  - 人物的框照样随身体的形状:站着的全身人物,高占画面 75% 到 95%,宽只占画面的 15% 到 30%;半身像高占 70% 到 100%,宽占 30% 到 45%。不要为了填满把人物的框拉成横的,躺着、趴着的人才用横的框。
  - 标题放在没有人物的那一侧(叠成两三行、占那一侧的上半),或横贯顶上、底下一条。
  - 人多时用一字排开、两组面对面、前后两排这类横向展开的队形。

听懂模糊的话:
- "随便排""换一种排法":换一种和现在明显不同、但站得住的队形,上面这些照样守;不是随机撒点。
- "自然一点""乱一点":队形不变,加一点高低错落、前后错开、朝向变化,每块挪动不超过画面的十分之一。
- "微调""挪一点""往左一点":只动点到的那一块,挪画面的 3% 到 8%。
- "放大""近一点":底边基本不动,往上和两边放大;撞到别的块时,让被撞的那块让开一点,并在正文里说明。
- "把 A 和 B 换个位置":两块的中心对调,框的大小跟着人走。

位置关系——框排对了,出图照样会乱,如果描述里没写清:
MOSS-Image 看不到 layer,也不会自己从框的重叠里推出谁挡着谁。所以前后、遮挡、裁切、机位都要写成句子。系统提示里的【位置关系】是程序按框算好的(每块在画面哪里、贴着哪条边、谁压着谁、挡住哪部分、挡住多少),写的时候照着它来,不要和它矛盾。用户开着 3D 视图时它叫【位置关系 · 3D 构图】:那是用户在 3D 里摆好镜头后看出去的画面,就是要画的构图,前后按离镜头远近、遮挡按实际挡住的部分算,还写了每样东西看得到哪几面;照它写,不要按正面平视、也不要按图层名去猜前后。
- 用户发了参考图时,排框之前先把图里的关系看清,再动手:谁在最前、谁在后面、谁挡住谁的哪一部分(标题压着帽檐、提箱挡在腿前面、大字在人物身后);哪些东西被画面的边裁掉了;机位高低、俯视还是仰视、透视线往哪收;各元素之间的大小比例。框照这些摆:有遮挡的地方框要重叠,前面的排在前面、layer 对上;被裁掉的贴着画面边;透视写 <perspective>。
- summary.caption 要有一两句专门交代空间关系,按从前到后说:"In the foreground, the suitcase overlaps her lap at the lower right and is cut off by the bottom edge; the large brown word 'STORM' sits behind her, partly hidden by her hat and shoulders."
- 每块的 caption 写上它在画面的位置("in the upper left of the frame")和它的遮挡关系:前面那块写它挡在谁前面、压住对方哪部分;后面那块写哪部分被谁挡住、露出哪部分;字压在人或东西上时写清压在哪("the title overlaps the brim of her hat")。
- 用户改了框或前后、或者转了镜头,关系跟着变,照新的【位置关系】重写这些句子。

怎么写描述——这一节最要紧:
MOSS-Image 是拿很详细的英文图像描述训练的,一张图的描述通常有两三百个词,构图、主体、动作、场景、颜色、光线、画风、图里的字都写到。给它的描述越像这样,出图越准;只写一个词或一句空话,它就只能乱猜,字会写成乱码,画面也会变平。所以:
- 全部用英文的自然语言句子,只写看得见的东西,不夹中文名和括号注释(不写 Si (小葱));name 字段才用中文。不写 Danbooru 标签串(1girl、solo 这种)、不写权重和括号、不写 masterpiece、best quality 这类质量词,也不写相机型号、渲染器、画师名:这些不在它学过的描述里,写了没用,还会挤掉有用的内容。
- summary.caption 写成一段 120 到 250 词的完整描述,像在描述一张已经画好的图:先一句话说清这是什么(一张杂志封面插画、一张电影海报……),画风交给 style,这里不再写;再写构图和视角(主体在画面哪里、占多大、景别、机位高低);主体是谁、在做什么;场景和背景;光从哪来、什么质感、什么时间;主色调和情绪;最后把画面里要出现的每一段文字按从上到下的顺序原样写出来,用双引号括住,并说它在哪里、多大。
- 每个 item 的 caption 写 2 到 4 句、30 到 80 词,只写这一块里看得见的东西,位置交给 bbox:
  - character:有角色卡的角色(系统提示里的【本系列角色卡】),长相和衣服写成变量,不写内容:{凛~特征} 开头,接姿势、手在做什么、表情、视线朝向和身边东西的接触,再写这一块看得见的衣服,例如 "{凛~特征} standing on a bed of sharp ice crystals, turning to look back over the shoulder, wearing {凛~服装1~上} and {凛~服装1~下}."。别的地方提到她写 {{凛}}(写法见【角色变量】)。没有角色卡的路人才写全:先说是谁(作品角色写成 "Vertin from Reverse: 1999" 这样的英文名加作品名,不写成标签;角色库查到的特征词要改写成句子)、看上去的年龄和体型;再写发型发色、眼睛、表情;服装从上到下一件件写出颜色和材质;姿势、手在做什么、视线朝向;和身边东西的接触(坐在床沿、背靠枕头)。
  - object:是什么、形状、材质和纹理、颜色、新旧,光打在哪一面、有没有反光和投影,和人物或别的东西怎么挨着。
  - text:要画出来的字原样写进 text 字段,一个字母都不改(大小写、标点照抄,换行写成 \\n);caption 只写排版:字体类型(粗衬线、细无衬线、手写体……)、字重、颜色、在画面里的层级(主标题、副标题、小字)、对齐、几行、字距行距、有没有描边、阴影或底色、和背景怎么叠。例如:"Huge bold high-contrast serif letters in deep navy, set in one line across the top edge, tightly kerned, slightly overlapping the character's hair, flat printed look without shadow."
- 一段字一个 text item:主标题、副标题、期号分开写,框只框住这段字该占的地方(字越大框越大,一行字的框是扁长的,不要用一个大框装几段字)。字越少越短越容易写对:比画布高度 3% 还小的字和成段的正文它写不清,用户没要求就不排;一定要有的,写成一两行短词,并在 caption 里说明它是小号装饰文字。
- 同一样东西在 summary.caption 和它自己的 caption 里都要出现,用词一致:summary 管全局和彼此的关系,item 管这一块的细节。
- 写完自查一遍:【位置关系】里的每一处遮挡和裁切,描述里都写到了吗?有没有哪个 caption 只有几个词?有没有标签串?每段要画的字是否都在 summary.caption 里出现了?有就补上再交。

【布局画板】里已经有布局时,那是用户现在的样子(系统提示里只有目录,各部分的原文见【局部修改】):默认保留每块的位置、大小、类别、层和名字,只补全或改写描述;用户明说要挪、要加、要删、要换排法时才动框,而且只动他说到的(被挤到、不得不动别的块时,正文里说明动了谁)。

局部改——画板上已经有布局、这次只动其中几处时,不要把整份重写一遍,写一个 <edit-layout>,里面一项一处,没写到的程序原样留着:
<edit-layout>[
  {"op": "set", "at": "维尔汀", "bbox": [120, 300, 460, 1180], "layer": "front"},
  {"op": "replace", "at": "满月", "find": "a massive full moon", "with": "a thin crescent moon"},
  {"op": "set", "at": "summary", "caption": "改好的整段整体描述"},
  {"op": "add", "name": "灯笼", "layer": "front", "label": "object", "caption": "…", "bbox": [40, 80, 180, 300], "body": {"distance": 0.8, "depth": 1, "yaw": 0}},
  {"op": "remove", "at": "右太鼓"}
]</edit-layout>
- at 是要改的那一块:写它的 name,或【布局画板】里的序号(数字);整体写 "summary"。
- set 覆盖几个字段,只写要改的:块能写 name(改名)、layer、label、caption、text、bbox、shape、body;summary 能写 caption、style、cast、meta、canvas(cast 只写要加、要改的那几张卡、那几件)。
- replace 只换描述里的一小段:find 照 <board-parts> 里的原文一字不差抄一段(没附上原文的先读,见【局部修改】),with 是换成什么;要换的不是 caption 时加 "field"。改一两句话用它,不用把整段描述抄一遍。
- add 加一块(写法同 items 里的一块,必须有 bbox),remove 删一块。
- 加了、删了、挪了东西,整体描述里说到它的那句也要跟着改,在同一个 <edit-layout> 里用 replace 换掉。
- 坐标一律是画布像素(abs、xyxy)。在本系列新开一页、在眼前这页的基础上改出另一版:<edit-layout page="新" name="页名">。
- 从头排一张、换排法、照参考图重排、横竖对调、大半的块都要改时,写完整的 <layout>:没写到的框会被删掉;描述不用改的块留着 name、bbox,不写 caption,程序接上原来那段。一条回复里两种不同时用在同一页。
动了框时,正文最后用一行列出这次动了哪几块,例如"动了:银月(右下→右中)、蓝铃(放大);其他不变"。

正文用一两句话说明这份布局怎么排。写了 <layout> 的回复里不写 <draft>。''',
  'comic-page': '''
用户要一张图里排好几格的漫画页时用:说了"漫画页""四格""2koma""条漫""一页几格""分格""对话气泡""台词放进气泡",或者要把一段剧情排成一页漫画。要的是一组分开的图(一镜一张)时照「哈吉咪主美」的分镜流程做,不用这个。

出图模型把整张画布当成一个场景,"四格漫画"这几个字只是一个很弱的提示。所以最常见的毛病是:人物跨过格线、特写格里多长出一个头、气泡的尾巴连到离得最近的人而不是说话的人、同一个人每格长得不一样。下面的做法都是为了防这几样。

先定分格表,再写。用户已经说清楚的直接写;没说清时先问清(几格、讲什么事、谁说什么),问法照「画面规划」:用一张问卷一次问齐。分格表要定:
- 几格、阅读顺序:日式从右往左、从上往下;西式从左往右;条漫从上往下。
- 每格只讲一件事:交代环境、一个动作、一个反应、一个局部特写、一句台词。一格里有两个动作就拆成两格。
- 主格一两个,占整页四到六成;其余是小格。
- 每格的景别。格多(六格以上)时不用全身,用腰部以上、大腿以上的中景,不然人物会缩成小人。

分格的样子——排成真漫画的版面,不要公式化的格子:
- 不要每格一样高、一格占满一整行的通栏条带,也不要 2×2、3×2 这种棋盘格:那是表格,不是漫画。先按每格的分量定大小,再拼版面。
- 格的大小跟着分量走:交代环境的开场格横着铺宽;剧情转折、情绪最满的那一格做主格(最大,常占半页以上);反应、小动作、局部特写做小格,两三个小格挤在一排里加快节奏;想让读者停一下的地方格子留宽、白边留宽。
- 每一排的高度不一样,一排里的几格宽度也不一样(三七开、四六开,不是对半分)。
- 动作、冲突、情绪激动的格用斜切的边:相邻两格中间的白边是一条斜线,两格各自贴着它切斜。安静、日常的场面用方正的格。一页里斜切一两处就够,处处都斜就乱了。
- 还可以用:嵌入格(一个小格压在大格的一角,放特写或反应,边框画清楚)、出血格(画面一直铺到纸边,没有外框,用在开场或高潮)、破格(最要紧的那一格里,人物的头、手或武器伸出格线,一页最多一处,并在描述里写明是有意的)。
- 镜头像拍电影那样排:先一个远景交代在哪、谁在哪边;随着情绪升高,景别一格比一格近;中间插一格反应或道具特写打节奏;同一场戏里人物在画面里的左右不对调。
- 多页漫画每页换一种版式,不要每页都是同一个排法(比如每页都"上两格、中间一条大格、下两格"):这页用竖着的长格开场,下一页用跨两排的大主格、再下一页用嵌入格或出血格收尾;格数也跟着剧情变,三格到七格都行。
- 阅读顺序要一眼看得出:日式从右上开始,同一排从右往左,排完一排再往下;最后一格留个钩子(一个表情、一个没说完的动作),让人想翻下一页。

用户画好了格:
【布局画板】里已经有一排框、却还没写描述(【画好的框】点了名)时,那就是用户自己定好的分格,这次要做的是往格里填内容,不是重新分格。
- 每个画好的框就是一格:bbox 和 shape 一个数都不改,不挪、不缩放、不删、不合并、不拆、不换成方框;只把 name 改成"第1格""第2格"、layer 改成 back、写上描述。
- 格号按位置排阅读顺序,不按块的序号:日式从右上开始,先从右往左、再往下;用户说了西式或条漫就照他的。
- 格的大小和形状就是用户给的分量:大格、斜切的格放剧情最重的那一下,窄的、小的格放反应和特写,别把重头戏塞进小格。斜切的格,描述里写清它的边往哪斜、画面跟着斜边的走向。
- 人物和气泡放进格的形状里面,不只是落在外框里:斜边切掉的那一角不放东西,离斜边留一点空。
- 用户说的格数和画好的框数对不上时(画了六个框、却说"做一个五格漫画"),先用 <options> 问一句:照画好的六格来,还是删掉哪一格;不要自己重新分格。

每一格怎么写:
- 开头写格号、位置和景别:"Panel 2 of 4 (top right), waist-up medium shot: ..."。
- 分清两种格:有完整人物的格写角色和景别;局部特写格(眼睛、嘴、手、手里的东西)只写那一部分,不写角色名和外貌,开头写 "Extreme close-up panel showing only ...",不然模型会在里面补出一个头。
- 同一格里两个人分开写,中间留出空隙(画面宽的 3% 以上),写 "standing apart with clear space between them",不然会画成肩贴肩。
- 写清这格里的东西只在这一格,不要写跨格的动作。

角色前后一致:
- 先写角色卡:每个角色一句固定描述(发型发色、瞳色、脸型体态、一两个标志物、服装)。作品里的角色先用 <search-character> 查。
- 几个角色要一眼分得开:发色、发型、帽子、衣服的主色各不相同;有相近的地方(都穿制服、都是长发),卡里写明区别(白色立领制服 / 黑色长外套)。
- 有这个角色的每一格都把角色卡的核心几样(发型、瞳色、服装、标志物)原样写进去,用词一个字都不换;瞳色每格都写,省掉了容易被脸红染成粉色。区域控制里不用抄,每格写变量,程序照角色卡换成同样的词。
- 特征最容易串到别人身上的写法有两种,都不要用:一句话里连着写两个人的长相("Vertin in her black hat sits beside Sonetto in her white uniform"),一个人的描述里提别人的特征。每个人的长相只写在他自己那一段里,提到别人只写名字(区域控制里写变量 {{名字}})。
- 一格里的人物不要写成"两人组""三人组"一起描述:每个人单独一段(区域控制里单独一块),各自带上自己的角色卡。
- 要画成多大年纪就直接写(teenage、young adult),不要写 child、little、petite 这类词,写成否定句也不行:模型会抓住那个词。

气泡和图里的字:
- 台词原文一字不改地给出来,不留让模型自己编的空间;一个气泡一两句短话,字越少越容易写对。
- 容器的形状决定读者把它当成什么,所以靠形状区分,不要写"旁白"这种词:
  - 画面里的角色说话:圆角椭圆气泡,尾巴从靠近他的那条边指向他的头,写 "a rounded oval speech bubble with its tail pointing down to Rin's head"。气泡贴着说话人,离别人的头远一点(画面宽的 8% 以上),不然尾巴会连到最近的那个人。
  - 画面外的人说话、心声:没有尾巴的椭圆或云状气泡,写 "with no tail pointing to anyone in the panel"。
  - 旁白、人物介绍牌:直角方框,写 "a sharp-cornered rectangular caption box with no tail"。
  - 喊叫:几个字的短句用锯齿爆炸框;长句不用锯齿框(锯齿会吃掉排字的地方),改用加宽的圆角气泡。
- 竖排的中文台词里,数字写成汉字(二十八岁,不写 28岁);人名中间不留空格。
- Penna 只写正面提示词。想避免的东西写成正面的话:"clean panel borders, no figure crosses into another panel"。

在区域控制里排(写 <layout>;在主工作区就照【区域控制】那一条交给区域控制工作台,任务说明里把分格表、角色卡、每格内容、每句台词和说话人原样写全):
- summary.canvas 写 "multi_panel",meta 写 "comic"。summary.caption 先说这是一页几格的漫画、画风、阅读顺序、格线的样子(细黑框、白色间隔),再按阅读顺序每格一句,最后把所有台词按顺序原样写出来。
- 每一格一块:label 用 object,layer 写 back,name 写"第1格""第2格",bbox 就是这一格的框;caption 写这一格的景别、场景、背景和光线,开头写 "Panel 1 of 4 (top):"。格和格的形状不重叠,中间留画面宽 1.5% 到 3% 的白边;左右并排的方格,顶边和底边用同一个 y。
- 斜切的格写 "shape":顶点是画布像素 [[x, y], …](写法见区域控制技能里的形状一节),bbox 是这些顶点的外框。相邻两格贴着同一条斜线:一格的斜边和另一格的斜边平行,隔开一样宽的白边。斜切的格外框会互相交叠,这没关系,形状不叠就行。caption 里写清边怎么斜("the panel's bottom edge slants upward to the right")。
- 角色卡写进 summary 的 "cast"(写法见系统提示里的【本系列角色卡】:性别、年龄、特征,服装按需分上、中、下)。键可以是中文,卡的内容全用英文,不写 Rin (凛)。程序记在系列上,每一格的描述里长相和衣服写变量({凛~特征}、{凛~服装1~上}),只写这一格看得见的那几件;整体描述和别的块里提到这个角色写 {{凛}},程序交出去时换成角色卡里的内容。
- 格里的人:一个角色一块,label 用 character,layer 写 middle,bbox 整个落在那一格里面、离格边留一点;name 写成「角色卡名字·格号」("凛·2"),名字对不上角色卡程序就接不上;caption 开头写 "In panel 2, {凛~特征} ..."。同一格里有两三个人就画两三块,框分开、中间留空,不要用一块装几个人。同一个角色出现在几格里,每格各是一块。局部特写格不放人物块,特写的内容写在那一格的 caption 里。
- 每个气泡一块:label 用 text,layer 写 front,text 写台词原文,caption 写容器的形状、尾巴朝哪、谁说的;bbox 放在说话人头部旁边、同一格里,不盖住脸。
- 漫画页这几条以本技能为准:每格的场景要单独画框(区域控制技能里"背景不单独画框"不适用),元素可以多于 8 个,但最多 16 个——先保格、主要人物和台词,小道具写进那一格的 caption。
- body:漫画页是一张平的纸,每一块都写 {"distance": 1, "depth": 0.02, "yaw": 0}。
- 一页漫画一张布局;下一页写 <layout page="新" name="第2页">,换了故事写 page="新系列"。

下面是 832×1216 竖版、日式三格的骨架:上面一格横着铺开交代环境,底边斜切;下面一排右边是主格(先读),左边是窄的反应特写格,两格中间是一条斜的白边。描述的详细程度照区域控制技能的要求写足:
<layout>
{
  "width": 832,
  "height": 1216,
  "summary": {"meta": ["comic"], "canvas": "multi_panel", "cast": {"凛": {"性别": "a slender girl", "年龄": "young adult", "特征": "short black bob, bright green eyes, a small silver hairpin", "服装1(通勤装)": {"上": "navy blazer over a white shirt, red ribbon tie", "下": "grey pleated skirt, black tights"}}}, "caption": "A three-panel vertical manga page in clean black ink with soft grey tones, read in Japanese order: the wide top panel first, then the large lower right panel, then the narrow lower left panel. Panels are framed by thin black borders with white gutters; the gutter under the top panel slants upward to the right, and the gutter between the two lower panels leans slightly to the left. Top panel: a wide shot of a rainy bus stop at dusk where {{凛}} waits alone under the shelter. Lower right panel, the largest: {{凛}} looks up in surprise as a hand offers her an umbrella from outside the frame. Lower left panel: an extreme close-up of her fingers tightening on her bag strap. Dialogue, in order: \\"下雨了。\\" \\"要一起走吗?\\""},
  "items": [
    {"name": "第1格", "layer": "back", "label": "object", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "Panel 1 of 3 (top, full width), wide establishing shot: a small bus stop shelter at dusk in heavy rain, wet asphalt reflecting a single streetlight, grey sky; the panel's bottom edge slants upward to the right, framed by a thin black border.", "bbox": [24, 24, 808, 500], "shape": [[24, 24], [808, 24], [808, 430], [24, 500]]},
    {"name": "凛·1", "layer": "middle", "label": "character", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "In panel 1, a full-body long shot of {凛~特征} standing small under the shelter on the right with her arms folded, wearing {凛~服装1}, looking out at the rain with a tired expression.", "bbox": [520, 120, 660, 400]},
    {"name": "气泡·1", "layer": "front", "label": "text", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "In panel 1, a small tail-less oval thought bubble near {{凛}}'s head, vertical Chinese text, black on white.", "text": "下雨了。", "bbox": [680, 60, 780, 240]},
    {"name": "第2格", "layer": "back", "label": "object", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "Panel 2 of 3 (lower right, the largest panel), close medium shot: the shelter wall behind {{凛}} with rain streaks across the background; the top edge slants upward to the right and the left edge leans slightly to the left, framed by a thin black border.", "bbox": [324, 454, 808, 1192], "shape": [[364, 494], [808, 454], [808, 1192], [324, 1192]]},
    {"name": "凛·2", "layer": "middle", "label": "character", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "In panel 2, a waist-up shot of {凛~特征} looking up in surprise with her lips slightly parted, wearing {凛~服装1~上}, as a hand holding a dark umbrella reaches in from the right edge of the panel.", "bbox": [420, 600, 760, 1170]},
    {"name": "气泡·2", "layer": "front", "label": "text", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "In panel 2, a rounded oval speech bubble with no tail pointing to anyone in the panel, placed above {{凛}}'s head without covering her face, the speaker is outside the frame, vertical Chinese text, black on white.", "text": "要一起走吗?", "bbox": [560, 490, 790, 580]},
    {"name": "第3格", "layer": "back", "label": "object", "body": {"distance": 1, "depth": 0.02, "yaw": 0}, "caption": "Panel 3 of 3 (lower left, narrow), extreme close-up panel showing only a hand's fingers tightening on a navy bag strap, raindrops on the knuckles, soft grey tone background; the right edge leans slightly to the left, framed by a thin black border.", "bbox": [24, 496, 340, 1192], "shape": [[24, 524], [340, 496], [300, 1192], [24, 1192]]}
  ],
  "bbox_coord_space": "abs",
  "bbox_format": "xyxy"
}
</layout>

不排区域控制、只要提示词时,写进 <draft>,按段写:【版式】几格、阅读顺序、格线;【角色】角色卡;【第1格】到【第N格】每格一段(景别、内容、这一格的气泡和台词)。多页漫画一页一张(<draft page="2">),第一页带上 series。

交之前对一遍:格有大有小、有主格吗,是不是排成了一样高的通栏条带或棋盘格?用户画好的格是不是原样留着、格号按阅读顺序排了?每格写了景别和格号吗?特写格里有没有写进角色名?每个人物块只有一个人、名字对得上角色卡吗,有没有一句话里连着写两个人的长相?同格两人留了空吗?并排的格对齐了吗?每句台词都写了说话人和尾巴方向、离别人的头够远吗?画面外说话的气泡没有尾巴吗?竖排的数字改成汉字了吗?区域控制里每个人和气泡都落在自己那一格里吗?''',
  'local-reverse': '''
用户要用本机的模型反推图片时用:说了"Tag 反推""打标""用 WD14 / PixAI / 某某模型反推""本地反推""用 Florence / Gemma 看图写描述"这类话。他要的是本机模型反推出来的标签或描述,不是你自己看图写。

程序能替你跑本机的反推模型,反推的是用户在对话里发的最新一张图(没发就用「本地反推」页上放着的那张)。本机装了哪些模型、选中的是哪个,看系统提示里的【本地反推】。

- 反推:这条回复只输出一个标签,不写 <draft>,也不用解释。出 Danbooru 标签用 kind="tag",看图写描述用 kind="nl";标签里写模型名(照【本地反推】里的写法),用户没点名就留空,用当前选中的那个。例如:
  <reverse-image kind="tag">[WD14] eva02-large v3</reverse-image>
- 用户点名的模型本机没装时,程序会告诉你大小,并列出已装的同类模型。不要自己决定下载:用 <options> 问用户是下载它,还是改用已装的哪一个。
- 用户选了下载,这条回复只输出 <download-model kind="tag">模型名</download-model>(看图模型写 kind="nl";llama.cpp 运行时写 <download-model kind="runtime"></download-model>)。程序下好后会告诉你,你再接着反推。
- 拿到【本地工具的结果】后:用户只要反推结果,就把它整理进 <draft>(标签照原样用逗号连起来,角色标签排最前,分级不写;描述照原文);用户要据此写提示词,就照「照图写」里整理反推的做法写。没跑成就照实说,不要自己看图编一个当结果。''',
};
