import Foundation

/// A page in a speaking activity is a lesson step. The original card key is
/// still used for packaged narration, and the original line IDs for practice.
struct PowerUpMissionPage: Codable, Equatable {
    let sourceID: String
    let index: Int
    let lineIDs: [String]
}

extension PowerUpCard {
    // Expand the two illustrated sheets when loading an existing course too.
    // Repeated flashcards in counting/Snap are a single board, not a page turn.
    func speakingSteps(level: Int, unit: Int) -> [PowerUpCard] {
        guard type == "rolePlayMission", missionPage == nil, wordChoices == nil,
              let images = previewImages, images.count == 2,
              images.allSatisfy({ $0.hasPrefix("pages/") }) else { return [self] }

        if level == 0, let pair = Self.starterPages[id] {
            let lines = speakingPromptsEn ?? []
            let indices = pair.0.lines + pair.1.lines
            guard indices.sorted() == Array(lines.indices) else { return [self] }
            return [pair.0, pair.1].enumerated().map { index, page in
                var step = pageStep(index, image: images[index], title: page.title, english: page.english)
                let originals = page.lines.map { lines[$0] }
                let originalIDs = page.lines.map { "\(id)-p\($0)" }
                let extraIDs = page.extra.indices.map { "\(step.id)-extra\($0)" }
                step.speakingPromptsEn = originals + page.extra
                step.missionPage = PowerUpMissionPage(sourceID: id, index: index, lineIDs: originalIDs + extraIDs)
                // Introductions belong with the family picture. The pet is a
                // separate tongue twister and must not repeat the name question.
                if index == 1 { step.replyTurns = nil }
                step.lilyGuideZh = page.guide
                return step
            }
        }
        if id.hasSuffix("-home"), images == ["pages/home-1.jpg", "pages/home-2.jpg"],
           let pair = Self.homePages[level]?[unit] {
            return [pair.0, pair.1].enumerated().map { index, page in
                var step = pageStep(index, image: images[index], title: page.title, english: page.english)
                step.missionPage = PowerUpMissionPage(sourceID: id, index: index, lineIDs: [])
                step.speakingPromptsEn = nil
                step.replyTurns = [PowerUpReplyTurn(questionEn: page.question, sampleEn: page.sample)]
                step.lilyGuideZh = page.guide
                if let crop = page.picture {
                    step.pageRegions = [PowerUpPageRegion(image: images[index], top: crop.top,
                                                        bottom: crop.bottom, left: crop.left, right: crop.right)]
                }
                return step
            }
        }
        // An unfamiliar edition has no audited boundaries. Keep its text and
        // pictures together instead of guessing which line belongs to which page.
        return [self]
    }

    private func pageStep(_ index: Int, image: String, title: String, english: String) -> PowerUpCard {
        var step = self
        if index != 0 { step.id = id + "-page2" }
        step.titleZh = title
        step.titleEn = english
        step.previewImages = [image]
        let regions = (pageRegions ?? []).filter { $0.image == image }
        step.pageRegions = regions.isEmpty ? nil : regions
        if index == 0 { step.cloudStarterZh = nil }
        return step
    }

    private struct Scene {
        let title: String
        let english: String
        let guide: String
        let lines: [Int]
        let extra: [String]
        init(_ title: String, _ english: String, _ guide: String, _ lines: [Int], extra: [String] = []) {
            self.title = title
            self.english = english
            self.guide = guide
            self.lines = lines
            self.extra = extra
        }
    }

    // Line numbers point to the source recording and progress ID. Story
    // illustrations do not have equal numbers of lines on the two pages.
    private static let starterPages: [String: (Scene, Scene)] = [
        "review-poster": (
            Scene("物品、数字和颜色", "Hello!", "听一听，在海报上找出物品、数字和颜色。", [0,1,2]),
            Scene("朋友和家人", "Friends and family", "指一指海报上的人物，说说他们是谁。", [3,4])),
        "u01-l10-c8": (
            Scene("介绍自己和家人", "My family", "找找影子对应的家人，再介绍一下你自己。", [1]),
            Scene("小宠物绕口令", "Tongue twister", "看看小红猫。先慢慢读，再试着连说三遍。", [0])),
        "school-find": (
            Scene("找教室里的物品", "In the classroom", "找找小鸟、书包、书柜和椅子，注意它们的颜色。", [0,1,2,3]),
            Scene("找小猫和柜子", "The cat and the cupboard", "看看小猫和柜子分别是什么颜色。", [4,5])),
        "school-act": (
            Scene("小鸟藏在哪儿", "Where's the bird?", "找找老师的包，演一演小鸟藏起来的情节。", [0,1]),
            Scene("小鸟又去哪儿了", "At the window", "看看窗户边发生了什么，接着演下去。", [2,3])),
        "u03-l05-c1": (
            Scene("花园里的食物", "In the garden", "指着图说说小兔子找到了什么。", [0,1]),
            Scene("布朗先生来了", "Mr Brown", "看看布朗先生的表情，猜猜他怎么了。", [2])),
        "u03-l06-c3": (
            Scene("兔子的早餐", "Breakfast", "先演小兔子，再演发现胡萝卜不见了的布朗先生。", [0,1]),
            Scene("道歉和感谢", "Sorry and thank you", "看看最后两格，演一演小兔子会说什么。", [2,3])),
        "u04-l05-c1": (
            Scene("魔法鱼的礼物", "The magic fish", "找出魔法鱼、大房子和花园。", [0,1,2]),
            Scene("国王和王后", "A king and a queen", "看看戴着王冠的两个人，他们变成了谁？", [], extra: ["A king and a queen."])),
        "u04-l06-c3": (
            Scene("遇见魔法鱼", "Three wishes", "模仿他们遇到魔法鱼、收到礼物的语气。", [0,1]),
            Scene("愿望的结局", "Goodbye!", "演一演生气的魔法鱼和失望的两个人。", [2,3])),
        "u05-l05-c1": (
            Scene("观察外貌", "Faces", "指一指发型、眼睛和嘴巴，说说其中的不同。", [0,1,2]),
            Scene("最好的朋友", "My best friend", "看看画板上的画像，猜猜最好的朋友是谁。", [3])),
        "u06-l05-preread": (
            Scene("生日礼物", "New toys", "找找小熊、气球和新玩具。", [0,1,2,3,4]),
            Scene("数数玩具", "How many toys?", "看看散落在各处的玩具，数一数。", [5])),
        "u06-l06-act": (
            Scene("看我的小熊", "Look at Teddy!", "指着小熊，演一演孩子拿到礼物的样子。", [], extra: ["Look at Teddy!"]),
            Scene("找回小熊", "Where's Teddy?", "先找找小熊藏在哪里，再演一演找到它的情景。", [0,1,2,3])),
        "u07-l05-pre": (
            Scene("动物在做什么", "Animal actions", "找找不同的动作，边说边做。", [0,1,2,3,4]),
            Scene("跳过小河", "Jump!", "看看谁在跳，跟着做一做。", [5])),
        "u07-l06-act": (
            Scene("比赛开始", "Ready, steady, go!", "数到三，发出比赛开始的口令。", [0]),
            Scene("朋友的帮助", "Jump with me!", "轮流演一演遇到困难和帮助朋友的动物。", [1,2,3,4])),
        "u08-l05-preread": (
            Scene("认识小英雄", "The heroes", "在图里找出四位小英雄。", [0,1,2]),
            Scene("海滩清洁日", "Clean the beach", "看他们一起做了什么，说出今天的活动。", [3])),
        "u08-l06-act": (
            Scene("海滩怎么了", "Please help me", "发现海滩上的垃圾时，可以怎么求助？", [0,1]),
            Scene("一起清洁海滩", "Working together", "演一演大家怎样帮忙和道谢。", [2,3])),
        "u09-l05-c1": (
            Scene("寻找动物", "Farm animals", "看看森林和池塘边藏着哪些动物。", [0,1]),
            Scene("五个好朋友", "Five good friends", "看看最后一格，数数聚在一起的好朋友。", [2])),
        "u09-l06-c3": (
            Scene("寻找小鸭", "Let's find him!", "小鸭不见了，试着招呼大家一起找。", [0]),
            Scene("救出小鸭", "Friends help friends", "演一演大家齐心协力救出小鸭的结局。", [1,2]))
    ]

    private struct Picture {
        var top: CGFloat = 0
        var bottom: CGFloat
        var left: CGFloat = 0
        var right: CGFloat = 100
    }

    private struct Home {
        let title: String
        let english: String
        let question: String
        let sample: String
        let picture: Picture?
        var guide: String { "看图听问题，试着用自己的话回答。需要时可以听示范。" }

        init(_ title: String, _ english: String, _ question: String, _ sample: String, picture: Picture? = nil) {
            self.title = title
            self.english = english
            self.question = question
            self.sample = sample
            self.picture = picture
        }
    }

    // One short, ungraded conversation about each printed Home Booklet page.
    private static let homePages: [Int: [Int: (Home, Home)]] = [
        1: [
            1: (Home("教室寻宝", "Classroom trail", "What can you see on the trail?", "I can see a pencil and a chair.", picture: Picture(bottom: 56)),
                Home("找蜡笔", "Where are the crayons?", "What colour is the crayon next to the pencil?", "It's red.", picture: Picture(bottom: 46, right: 64))),
            2: (Home("眼睛的颜色", "Eye colour", "What colour are your eyes?", "My eyes are brown."),
                Home("画出身体", "The body game", "Which parts of the face can you see?", "I can see a nose and a mouth.")),
            3: (Home("找不同", "Odd one out", "Which animal is in the first row?", "It's a cow."),
                Home("神奇的动物", "Crazy animals", "What colour is the animal's body?", "It's white.")),
            4: (Home("购物清单", "Shopping lists", "Can you name two things on the shopping lists?", "Bread and apples."),
                Home("喜欢的水果", "Favourite fruit", "Do you like bananas?", "Yes, I do.")),
            5: (Home("玩具方格", "Toy puzzle", "Which toys can you see?", "A teddy, a radio and a balloon."),
                Home("谁的玩具", "Whose toy?", "What colour is the bike?", "It's blue.", picture: Picture(bottom: 56, right: 64))),
            6: (Home("认识动物", "Name the animals", "Which animal has a very long neck?", "The giraffe."),
                Home("数一数车", "Counting vehicles", "What colour are the cars?", "They're red.")),
            7: (Home("运动接龙", "What comes next?", "What colour is the skateboard?", "It's blue."),
                Home("公园里", "In the park", "What is the boy in red doing?", "He's riding a bike.", picture: Picture(bottom: 57, right: 66))),
            8: (Home("家里有什么", "House words", "Name two things in the picture.", "A sofa and a clock."),
                Home("卧室寻宝", "In the bedroom", "Where is the chair?", "It's next to the desk.")),
            9: (Home("给衣服涂色", "Clothes", "Which clothes would you take on holiday?", "A hat and a T-shirt."),
                Home("假期活动", "At the beach", "What do you like doing at the beach?", "I like playing in the sand."))
        ],
        2: [
            1: (Home("农场风景", "At the farm", "What can you see in the countryside?", "I can see a river.", picture: Picture(bottom: 55)),
                Home("日常活动", "Daily routines", "What is the girl doing in picture three?", "She's having a shower.", picture: Picture(bottom: 60))),
            2: (Home("星期谜题", "Days of the week", "What's your favourite day?", "Saturday is my favourite day."),
                Home("家里的规则", "Home rules", "What must you do at home?", "I must clean my teeth.")),
            3: (Home("猜职业", "Guess who", "Who is riding a horse?", "The farmer."),
                Home("化装派对", "Costumes", "What would you like to be at the party?", "I'd like to be a pirate.")),
            4: (Home("家庭照片", "Family photos", "How many cousins are in the photo?", "There are two cousins.", picture: Picture(bottom: 55)),
                Home("物品归属", "Whose is it?", "How do you say the box belongs to you?", "It's mine.")),
            5: (Home("动物的动作", "Animal movements", "Which animals can fly?", "Bats and parrots can fly."),
                Home("野生动物园", "Wildlife park", "Which animals are opposite the bears?", "The lions.")),
            6: (Home("天气符号", "Weather trail", "What colours can you see in the rainbow?", "I can see red and yellow."),
                Home("天气和衣服", "Crazy clothes", "What would you wear on a cold day?", "I'd wear a coat and boots.")),
            7: (Home("挑选菜单", "Choose a menu", "Which food would you choose?", "I'd choose pasta."),
                Home("厨房帮手", "In the kitchen", "What did the boy carry?", "He carried the plates.")),
            8: (Home("城市地标", "Around town", "Where can you go on a ride?", "At the funfair."),
                Home("安排出行", "Daisy's list", "Where can you go to borrow books?", "To the library.")),
            9: (Home("破解图案", "Picture code", "What colour is the apple?", "It's red."),
                Home("说说你的选择", "Compare the pictures", "Which activity looks the most difficult to you?", "I think doing maths looks the most difficult."))
        ],
        3: [
            1: (Home("节目时间", "TV programmes", "What kind of programme would you like to watch?", "I'd like to watch a programme about animals."),
                Home("小时候的本领", "When I was little", "What could you do when you were five?", "I could ride a bike.")),
            2: (Home("生肖动物", "Animal years", "Which animals can you see on the calendar?", "I can see a tiger and a rabbit."),
                Home("早餐吃什么", "Breakfast", "What did you have for breakfast?", "I had some bread and milk.")),
            3: (Home("动物之最", "Amazing facts", "Which animal is the tallest?", "The giraffe is the tallest."),
                Home("身体不舒服", "Feeling ill", "What can you say when your throat hurts?", "I've got a sore throat.")),
            4: (Home("热带小岛", "Tropical island", "What can you see on the island?", "I can see a tree."),
                Home("丛林动物", "In the jungle", "Which animals can you see?", "I can see monkeys and elephants.")),
            5: (Home("舞台服饰", "On stage", "What could you make for a king?", "I could make a crown."),
                Home("物品的材料", "Materials", "What is the pencil made of?", "It's made of wood.")),
            6: (Home("押韵词", "Rhymes", "Which word rhymes with boat?", "Coat rhymes with boat.", picture: Picture(bottom: 67)),
                Home("学校科目", "School subjects", "Which subject do you like best?", "I like geography best.")),
            7: (Home("用手势拼职业", "Fingerspelling", "Can you spell the job of someone who cooks?", "C, O, O, K."),
                Home("长大以后", "Jobs", "Which job would you like to do?", "I'd like to be a photographer.")),
            8: (Home("地图上的方向", "Find your way", "Which direction is opposite to west?", "East."),
                Home("过桥问路", "Directions", "How do you get to the other side of the river?", "Go over the bridge.")),
            9: (Home("收拾行李", "Packing", "What do you need for a holiday?", "I need my passport."),
                Home("假期日记", "A holiday diary", "How would you describe your last holiday?", "It was exciting."))
        ],
        4: [
            1: (Home("生日月份", "Birthday months", "Which month is your birthday in?", "My birthday is in July."),
                Home("猜交通工具", "Guess what it is", "What might the wheel belong to?", "It might belong to a bicycle.")),
            2: (Home("大自然找词", "The natural world", "Which animal in the photos can fly?", "The eagle can fly."),
                Home("看图描述", "Picture instructions", "What can you see near the river?", "I can see a tree.")),
            3: (Home("聊聊经历", "Have you ever?", "Have you ever travelled by plane?", "Yes, I have."),
                Home("运动和音乐", "Sport and music", "Which instrument has strings?", "The violin has strings.")),
            4: (Home("读人物介绍", "Life stories", "What have you learnt to do this year?", "I've learnt to play the guitar."),
                Home("昨天的这个时候", "What time was it?", "What were you doing at eight yesterday morning?", "I was having breakfast.")),
            5: (Home("季节故事", "Season stories", "What will you do if it snows?", "I'll make a snowman."),
                Home("趣味问答", "Jokes", "Which joke do you like best?", "I like the one about the maths book.")),
            6: (Home("职业密码", "Jobs code", "Which job is hidden in the second line?", "A pilot.", picture: Picture(bottom: 43)),
                Home("未来的职业", "Future jobs", "What do you want to do when you grow up?", "I'd like to be a pilot.")),
            7: (Home("家居方格", "Things at home", "Name two things you can see in the grid.", "A key and a comb."),
                Home("物品的用途", "What is it used for?", "What is a fridge used for?", "It's used for keeping food cold.")),
            8: (Home("火箭找词", "Amazing rocket", "Can you name two planets?", "Jupiter and Mars."),
                Home("太空旅行", "Space travel", "Which planet would you like to visit?", "I'd like to visit Mars.")),
            9: (Home("烘焙材料", "Baking", "Which ingredients do you need to make scones?", "I need flour, milk and butter."),
                Home("心情披萨", "Emotions pizza", "What makes you feel happy?", "Playing with my friends makes me feel happy."))
        ]
    ]
}
