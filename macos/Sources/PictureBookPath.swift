import Foundation

/// Human-authored teaching notes. Only a matching managed edition supplies the
/// sentences, page images and audio. Page indices start after the cover.
struct RAZLesson {
    typealias Target = (page: Int, word: String, hint: String)
    let unit: String
    let title: String
    let goal: String
    let activity: String
    let targets: [Target]

    init(_ unit: String, _ title: String, _ goal: String, _ activity: String, _ targets: [Target]) {
        self.unit = unit
        self.title = title
        self.goal = goal
        self.activity = activity
        self.targets = targets
    }

    private static let byID: [String: (lesson: RAZLesson, path: PictureBookPath)] = {
        var result = [String: (RAZLesson, PictureBookPath)]()
        for (level, books) in [("b", levelB), ("c", levelC), ("d", levelD)] {
            let ordered = books.sorted { left, right in
                if left.value.unit != right.value.unit {
                    return left.value.unit.compare(right.value.unit, options: .numeric) == .orderedAscending
                }
                return left.key < right.key
            }
            for (i, entry) in ordered.enumerated() {
                let book = entry.value
                let path = PictureBookPath(unit: book.unit, goal: book.goal, activity: book.activity, position: i + 1)
                result[String(format: "raz-%@-%02d", level, entry.key)] = (book, path)
            }
        }
        return result
    }()

    static func find(_ id: String) -> RAZLesson? { byID[id]?.lesson }
    static func path(_ id: String) -> PictureBookPath? { byID[id]?.path }
}

struct PictureBookPath {
    let unit: String
    let goal: String
    let activity: String
    let position: Int

    fileprivate static func lesson(for id: String) -> PictureBookPath {
        lessons[id] ?? RAZLesson.path(id) ?? PictureBookPath(
            unit: "自由阅读", goal: "我会看图说一句英语",
            activity: "挑一幅喜欢的画，指着它说一句书里的话。", position: .max
        )
    }

    // 课号只用于匹配原书。单元和课在这里的排列决定推荐顺序，不改变书架顺序。
    private static let lessons: [String: PictureBookPath] = {
        typealias Lesson = (number: Int, goal: String, activity: String)
        let units: [(name: String, lessons: [Lesson])] = [
            ("介绍身边的事物", [
                (1, "我会介绍几种蔬菜", "看看餐桌，选一样菜，用 This is… 介绍它。"),
                (4, "我会说出水果的名字", "当一回水果店老板，用 This is… 介绍两种水果。"),
                (7, "我会叫出动物宝宝的名字", "画一只动物宝宝，用 This is… 把它介绍给家人。"),
                (32, "我会介绍森林里的动植物", "画一片小树林，指着一棵树和一只动物介绍它们。"),
                (12, "我会说出自己的五官", "照照镜子，指着鼻子说 This is my…，再换个地方试试。"),
                (13, "我会介绍身体的各个部位", "指指自己的手和脚，分别用 This is my… 说出来。"),
                (59, "我会介绍万圣节的装扮", "画一套万圣节装扮，用 This is my… 介绍其中一样。"),
                (65, "我会带客人认识家里的房间", "当小导游，从家门口走到厨房，一路介绍经过的地方。"),
                (5, "我会介绍房间里的物品", "找一件东西说 Here is…，再找几本书说 Here are…"),
                (92, "我会介绍我们住的地方", "用积木搭一座小楼，用 This is our… 介绍大家共用的地方。")
            ]),
            ("找一找，数一数", [
                (64, "我会说出游行队伍里有什么", "让玩具排成游行队伍，用 I see… 说说你看到了什么。"),
                (47, "我会说我们在商场看到了什么", "想想上次逛商场的情景，用 We see… 说出两样东西。"),
                (43, "我会说小鱼看见了什么", "拿手当小鱼，游过房间，替它说说沿途的发现。"),
                (67, "我会找出身边的形状", "在窗外找一个圆形或三角形，用 I see… 说出来。"),
                (33, "我会说小仓鼠有哪些东西", "画个仓鼠窝，用 The hamster has… 介绍里面的东西。"),
                (66, "我会说出汽车的部件", "看看玩具车，用 A car has… 说说你能指到的部件。"),
                (85, "我会介绍房子上的节日装饰", "画一座节日小屋，用 This house has… 介绍你的装饰。"),
                (16, "我会用英语数小猫", "画一只小猫，再添一只。每画一次就用英语数一遍。"),
                (29, "我会说谁有几个南瓜", "把画好的南瓜分给玩偶，用 has 说说每个玩偶有几个。"),
                (38, "我会用英语数绵羊", "睡前闭上眼睛，用 I count… 数数跳过篱笆的小羊。"),
                (24, "我会边倒数边说出池塘里的动物", "画三条鱼、两只青蛙，用 I see… 从多到少报数。"),
                (27, "我会说自己存了多少钱", "画几张玩具钞票，放进存钱罐时用 I save… 报出金额。")
            ]),
            ("描述颜色和外形", [
                (35, "我会说出眼前的颜色", "在房间里找三种颜色，每找到一种就说 I see…"),
                (63, "我会用颜色区分小蛇", "画两条不同颜色的小蛇，指着一条说 This snake is…"),
                (69, "我会描述小鸟的羽毛颜色", "给小鸟涂上喜欢的颜色，用 This bird is… 介绍它。"),
                (31, "我会说水果可能有哪些颜色", "想想苹果有哪几种颜色，用 Fruits can be… 说一说。"),
                (36, "我会描述一双鞋的样子", "挑一双鞋，用 These shoes are… 说颜色，再说大小。"),
                (93, "我会说出纽扣的形状和大小", "看看衣服上的一颗纽扣，用两个词形容它。"),
                (51, "我会描述彩蛋上的花纹", "在纸上画一颗彩蛋，用 This egg is… 说说你的设计。"),
                (9, "我会描述自己的头发", "对着镜子，用 My hair is… 说说头发的长短和颜色。"),
                (71, "我会说出两只兔子的不同", "画一大一小两只兔子，分别用 This rabbit is… 介绍它们。"),
                (78, "我会描述昆虫的特征", "画一只有斑点或条纹的小虫，遮住画，说个特点让家人猜。"),
                (99, "我会描述蜥蜴的皮肤和花纹", "选一只书里的蜥蜴，说两个特点，让家人找出是哪只。"),
                (42, "我会向不同颜色的蝴蝶问好", "画两只不同的蝴蝶，问好时加上颜色，让人听出你在叫谁。")
            ]),
            ("表达心情和喜好", [
                (26, "我会看表情说心情", "请家人做个表情，你用 This face is… 猜猜是什么心情。"),
                (48, "我会说小浣熊是饿了还是饱了", "演一演小浣熊吃饭前后的样子，分别说说它怎么了。"),
                (20, "我会说我喜欢玩什么", "想想在公园最爱做的事，用 I like to… 告诉家人。"),
                (39, "我会说自己最爱哪种花", "给家人画一束花，用 I love… 说说你选了什么花。"),
                (45, "我会说我喜欢海盗故事里的什么", "画一张藏宝图，指着最喜欢的东西说 I love…"),
                (34, "我会介绍心爱的玩具熊", "抱起一个毛绒玩具，说说它的样子，再告诉它你有多喜欢它。"),
                (56, "我会说什么让我开心", "看看书里有哪些让你开心的事，选两样说给家人听。"),
                (95, "我会说什么能把我逗笑", "想想哪些朋友常把你逗笑，用 …make me laugh 说说看。"),
                (83, "我会讲自己梦见了什么", "给今晚的梦画一张图，用 I dream about… 讲给玩偶听。"),
                (98, "我会说什么吓人、什么不吓人", "画两张面具，用 scary 和 not scary 说说你的感受。")
            ]),
            ("说说谁会做什么", [
                (10, "我会说出自己的本领", "做一个拿手的动作，用 I can… 说出你在做什么。"),
                (17, "我会说我们怎样发出声音", "和家人一起拍手、跺脚，每次先说 We can… 再做动作。"),
                (40, "我会教别人做舞蹈动作", "当小老师，用 You can… 教玩偶跳两步舞。"),
                (49, "我会说自己怎样滑冰", "让两根手指在桌上滑冰，用英语说说滑得快还是慢。"),
                (19, "我会介绍小狗的本领", "假装在参加小狗才艺秀，用 My dog can… 报两个节目。"),
                (37, "我会说大猫在做什么", "请家人学猫做动作，你来给这只大猫配音。"),
                (96, "我会描述玩具怎样动", "让玩具动起来，用 This toy… 说说它是滚、跳还是转。"),
                (53, "我会介绍运动员的动作", "当运动会解说员，用 Some athletes… 说两种运动。"),
                (74, "我会说长辈们有哪些爱好", "演一演家里长辈爱做的事，再用英语说出来。"),
                (58, "我会说肌肉帮我做什么", "伸个懒腰，再笑一笑，用 Muscles help me… 讲讲肌肉的功劳。")
            ]),
            ("说清去处和方位", [
                (22, "我会说向上和向下", "一边说 up 或 down，一边让双手跟着口令动。"),
                (8, "我会说动物进来还是出去", "拿盒子当小屋，让玩具动物进进出出，边玩边说 in 和 out。"),
                (3, "我会说小鸟飞过了哪里", "用手扮小鸟飞过桌面，用 over 说说它飞过了什么。"),
                (2, "我会说自己要去哪儿", "画出你喜欢去的地方，用 I go to… 说给家人听。"),
                (6, "我会说他跑到了哪里", "给小人偶画一条路线，每到一站就说 He runs to…"),
                (84, "我会用英语告诉别人去哪儿", "在纸上画两个地点，用 Go to… 指挥玩偶去其中一个。"),
                (11, "我会介绍出行方式", "想想去旅行能坐什么，用 You can go… 推荐一种交通工具。"),
                (41, "我会区分水上和水里的活动", "画两个人，一个划船，一个游泳。用 on 和 in 说说他们在哪儿。"),
                (30, "我会问这里住着谁", "画个动物的家，用英语问问这里住着谁，再揭晓答案。"),
                (79, "我会告诉别人藏在哪里", "把玩偶藏好，用学过的方位词给家人一条英文线索。")
            ]),
            ("说感受，作比较", [
                (55, "我会说出听到了什么", "闭上眼睛听一会儿，睁眼后用 I hear… 说出一种声音。"),
                (89, "我会形容声音听起来怎样", "先轻轻拍手，再大声拍手，用 This sounds… 比一比。"),
                (86, "我会说闻到了哪种食物", "开饭时闻一闻，用 I smell… 猜一道菜。"),
                (44, "我会形容气味", "闻闻熟悉的水果，用 This smells… 说说它的气味。"),
                (76, "我会说食物尝起来怎样", "吃一口喜欢的水果，用 This tastes… 说说是什么味道。"),
                (80, "我会描述手摸到的感觉", "摸摸枕头，再摸摸桌子，用 This feels… 说出不同。"),
                (91, "我会说东西看起来怎么样", "看看收拾前后的桌面，分别用 This looks… 形容一下。"),
                (18, "我会分辨冷和热", "画一杯热饮和一根冰棒，用 hot 和 cold 说说区别。"),
                (25, "我会成对说出相反的词", "打开书，再合上，边做边说 open 和 closed。"),
                (54, "我会说东西干不干净", "看看洗手前后的双手，用 clean 和 not clean 说一说。"),
                (61, "我会说一个动作友不友好", "说说推秋千和推人有什么不同，哪一个可以说 nice？"),
                (60, "我会说图里的做法安不安全", "选两幅书里的图，用 safe 和 not safe 提醒玩偶。"),
                (75, "我会说春天和秋天的不同", "画出同一棵树的春天和秋天，用 in spring 和 in fall 介绍两幅画。")
            ]),
            ("边说边动手做", [
                (73, "我会请别人笑一笑", "当小摄影师，用 Smile at… 请家人对着玩偶笑一笑。"),
                (88, "我会说用什么写字", "摆好两种笔，用 Write with… 告诉家人该用哪支。"),
                (52, "我会邀请别人放不同的风筝", "画出你想放的风筝，用 Fly… 邀请家人一起放。"),
                (87, "我会说想做什么形状的饼干", "用橡皮泥开饼干店，用 Make… 给小厨师下订单。"),
                (94, "我会教别人设计南瓜灯", "先用 Make… 说出想做的图案，再把它画在纸南瓜上。"),
                (77, "我会说自己搭了什么", "用积木搭一样东西，完成后用 I build… 介绍它。"),
                (68, "我会边画兔子边讲步骤", "一笔笔画小兔，每画一个部位就用 I draw… 说出来。"),
                (72, "我会说餐具摆在哪儿", "给玩偶摆餐桌，边摆边用 I put… here 说出每一步。"),
                (50, "我会说冰淇淋里加了什么", "画一杯冰淇淋，每添一样配料就说 I add…"),
                (97, "我会教别人拌沙拉", "把画好的蔬菜当食材，用 Add… 请家人一样样放进碗里。"),
                (90, "我会说从收鸡蛋到吃鸡蛋的步骤", "用纸团当鸡蛋，边说边演捡蛋、数蛋和做早餐。"),
                (46, "我会按顺序讲做蛋糕的过程", "假装和玩偶一起烤蛋糕，用 Now we… 讲出三个步骤。")
            ]),
            ("连起来讲故事", [
                (14, "我会讲早上穿衣的顺序", "明早穿衣时，用 I put on… 连着说出穿了哪三样。"),
                (15, "我会讲自己怎么收拾书包", "拿起两件文具，边装书包边用 I get my… 说出它们的名字。"),
                (28, "我会讲上学前做了哪些准备", "扮演要上学的小朋友，从拿起书包讲到出门前的拥抱。"),
                (57, "我会讲怎样照顾小宝宝", "抱着玩偶，边哄宝宝边用两句话说说你做了什么。"),
                (81, "我会讲自己为妈妈做的事", "选两件想为妈妈做的事，一边表演一边用 for Mom 讲出来。"),
                (82, "我会讲和爸爸一起度过的一天", "画两幅和爸爸一起玩的画，用 Dad and I… 串起来讲一讲。"),
                (23, "我会讲和妈妈一起扮动物的故事", "和家人轮流变成两种动物，演一演，再讲讲你们变成了谁。"),
                (62, "我会问东西在谁手里", "让玩偶轮流传球。每传一次，用英语问球在谁手里，再回答。"),
                (21, "我会讲春天的天气怎么变", "画出春天两种不同的天气，按先后顺序给画配音。"),
                (70, "我会讲一场雨的故事", "画出下雨前、下雨时和雨后的天空，用 I see… 连起来讲一遍。")
            ])
        ]
        var result: [String: PictureBookPath] = [:]
        for (index, unit) in units.enumerated() {
            for lesson in unit.lessons {
                let id = String(format: "raz-a-%02d", lesson.number)
                result[id] = PictureBookPath(
                    unit: "\(index + 1) · \(unit.name)", goal: lesson.goal,
                    activity: lesson.activity, position: result.count + 1
                )
            }
        }
        return result
    }()
}

extension PictureBookSummary {
    var learningPath: PictureBookPath { .lesson(for: id) }
}

extension PictureBook {
    var learningPath: PictureBookPath { .lesson(for: id) }
}
