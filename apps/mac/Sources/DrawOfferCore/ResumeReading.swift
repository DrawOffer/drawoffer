import Foundation

/// 从用户刚选的那份简历原文里挑出公司和项目的名字（Web `reading/readingPlan.ts`），面试官读到一行、白板上写一条。
/// 只取原文写明的内容，拿不准就不取：宁可少写一条，也不显示奇怪的词。
public enum ResumeReading {
    enum Section { case school, company, project, other }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
    private static func hit(_ regex: NSRegularExpression, _ text: String) -> Bool { regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
    private static func swap(_ regex: NSRegularExpression, _ text: String, _ with: String) -> String { regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: with) }

    nonisolated(unsafe) private static let headings: [(Section, NSRegularExpression)] = [
        (.school, regex(#"^(?:教育(?:背景|经历|经验|信息)?|学历(?:背景|信息)?|学习经历|education(?:background)?)$"#)),
        (.company, regex(#"^(?:(?:实习|工作|职业|任职)(?:经历|经验|背景)|实习(?:与|及|和|/)?工作(?:经历|经验)|工作(?:与|及|和|/)?实习(?:经历|经验)|(?:work|professional|internship)?experiences?|internships?|employment(?:history)?)$"#)),
        (.project, regex(#"^(?:(?:个人|科研|重点|核心|主要|相关|开源|课程)?项目(?:经历|经验|实践|成果|作品)?|projects?(?:experiences?)?)$"#)),
        (.other, regex(#"^(?:(?:个人|基本|联系|专业|职业|核心|相关|掌握|it|计算机)?(?:信息|资料|技能|优势|特长|能力|技能与证书|技能证书|技能特长)|技能.{0,6}|(?:校园|社团|社会|科研|学术|竞赛|比赛|获奖|志愿|学生工作|课外|组织|培训)(?:经历|经验|实践|活动|情况|成果)?|(?:荣誉|奖项|证书|获奖|资格)[\u4e00-\u9fa5]{0,6}|(?:自我|个人)(?:评价|简介|总结|介绍|陈述|概述)|求职意向|求职信息|期望职位|兴趣爱好|语言能力|论文.{0,4}|发表论文|专利.{0,4}|作品集?|开源贡献|summary|(?:technical|professional)?skills?|awards?(?:&?honou?rs?)?|honou?rs?.*|certificat\w+|publications?|languages?|interests?|activities|profile)$"#)),
    ]
    nonisolated(unsafe) private static let numbered = regex(#"^[\s\d一二三四五六七八九十]*[、.．]"#)
    nonisolated(unsafe) private static let symbols = regex(#"[\s:：|｜·•■◆●▍▌◼►▶【】\[\]()（）\-—_#*]"#)
    nonisolated(unsafe) private static let han = regex(#"[\u4e00-\u9fa5]"#)
    nonisolated(unsafe) private static let englishTail = regex(#"[A-Za-z&]+$"#)

    static func section(_ text: String) -> Section? {
        let bare = swap(symbols, swap(numbered, text, ""), "")
        guard !bare.isEmpty, bare.count <= 24 else { return nil }
        // “教育经历 EDUCATION”这种中英并列的只看中文
        let chinese = hit(han, bare) ? { let cut = swap(englishTail, bare, ""); return cut.isEmpty ? bare : cut }() : bare
        return headings.first { hit($0.1, chinese) }?.0
    }

    private static let month = #"(?:19|20)\d{2}(?:\s*[./年-]\s*(?:1[0-2]|0?[1-9])(?!\d)\s*月?|\s*年)?"#
    /// 起止时间：两头都要有。只有一个日期的多半是获奖、证书或出生年月
    nonisolated(unsafe) private static let period = regex(month + #"\s*(?:[-\u2010-\u2015−~～至到]|to)+\s*(?:"# + month + #"|至今|现在|今|present|now)"#)
    nonisolated(unsafe) private static let role = regex(#"(?:实习|实习生|工程师|程序员|架构师|经理|专员|助理|主管|总监|运营|开发|设计|设计师|分析师|研究员|研究生|顾问|教师|老师|讲师|会计|出纳|审计|编辑|记者|销售|客服|翻译|测试|前端|后端|客户端|算法|产品|策划|负责人|组长|队长|部长|主席|干事|班长|成员|队员|组员|管培生|店长|项目|独立完成|独立开发|全栈|兼职|全职|远程|本科|硕士|博士|大专|学士|intern|engineer|developer|manager|assistant|analyst|designer|leader?|member)$"#)
    nonisolated(unsafe) private static let owner = regex(#"(?:负责人|组长|队长|成员|队员|组员|工程师|实习生|经理|独立完成|独立开发|leader|developer|(?:个人|团队|课程|小组)项目)$"#)
    nonisolated(unsafe) private static let department = regex(#"(?:部|部门|组|小组|中心|事业部|事业群)$"#)
    nonisolated(unsafe) private static let refused = regex(#"[，,。；;：:！？!?、%@]|https?|^\d+$|^(?:时间|日期|学历|专业|地点|城市|部门|职位|职务|岗位|角色|身份|主修|课程|成绩|排名|技术栈|开发环境|项目(?:名称|简介|描述|背景|地址|角色|时间)|公司(?:名称)?|学校(?:名称)?|单位|gpa|出生|年龄|籍贯|起止|在校|至今)|^(?:北京|上海|天津|重庆|广州|深圳|杭州|南京|苏州|成都|武汉|西安|长沙|郑州|合肥|厦门|青岛|宁波|无锡|济南|福州|珠海|东莞|佛山|大连|沈阳|香港|澳门)市?$|^(?:负责|参与|主导|获得|荣获|担任|使用|通过|完成|实现|协助|熟悉|掌握|了解|熟练|撰写|搭建|优化|设计并|根据|针对|对接|带领)"#)
    nonisolated(unsafe) private static let wordy = regex(#"[\u4e00-\u9fa5A-Za-z]{2}"#)
    nonisolated(unsafe) private static let bullet = regex(#"^\s*(?:[•●○■◆▪·*]|[-\u2010-\u2015]\s|\d+[.、)）]\s*(?!\d))"#)
    nonisolated(unsafe) private static let projectGap = regex(#"\s{2,}|\t|[|｜•·：:]|\s[-\u2010-\u2015/]\s|(?<=[\u4e00-\u9fa5）)]) (?=[\u4e00-\u9fa5（(])"#)
    nonisolated(unsafe) private static let companyGap = regex(#"\s{2,}|\t|[|｜•·：:]|\s[-\u2010-\u2015/]\s|(?<=[\u4e00-\u9fa5）)]) (?=\S)|(?<=\S) (?=[\u4e00-\u9fa5（(])"#)
    nonisolated(unsafe) private static let edges = regex(#"^[\s,，\-\u2010-\u2015/（(【\[《]+(?![^（(]*[）)])|[\s,，\-\u2010-\u2015/]+$"#)

    static func dated(_ line: String) -> Bool { hit(period, line) }

    private static func plausible(_ word: String) -> Bool {
        // 汉字算 2、其余算 1；太长的不显示，不截断
        let size = word.reduce(0) { $0 + (($1.unicodeScalars.first?.value ?? 0) > 255 ? 2 : 1) }
        return size >= 3 && size <= 44 && hit(wordy, word) && !hit(refused, word)
    }

    /// 从带起止时间的一行里取公司或项目名；认不出就返回 nil。
    static func name(_ text: String, in section: Section) -> String? {
        if hit(bullet, text) { return nil }
        let split = swap(section == .project ? projectGap : companyGap, swap(period, text, "  "), "\u{1}")
        let parts = split.split(separator: "\u{1}").map { swap(edges, String($0), "").trimmingCharacters(in: CharacterSet(charactersIn: "《》").union(.whitespaces)) }.filter { !$0.isEmpty }
        // 公司名写在职位前后都有，只看前两段；项目名里带“设计”“算法”很常见，短的才当成职位
        return parts.prefix(2).first { part in
            guard plausible(part) else { return false }
            return section == .company ? !hit(role, part) && !hit(department, part) : !hit(owner, part) && !(hit(role, part) && part.count <= 6)
        }
    }

    /// 简历原文里的公司和项目，按出现的先后，至多 `most` 个。
    public static func experiences(_ text: String, most: Int = 5) -> [String] {
        var current: Section?, out: [String] = []
        for line in text.components(separatedBy: .newlines) where !line.allSatisfy(\.isWhitespace) {
            if let next = section(line) { current = next; continue }
            guard let current, current == .company || current == .project, hit(period, line), let name = name(line, in: current), !out.contains(name) else { continue }
            out.append(name)
            if out.count == most { break }
        }
        return out
    }
}
