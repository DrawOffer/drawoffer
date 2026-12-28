import Testing
@testable import DrawOfferCore

@MainActor @Test func signedOutJumpsLeaveNoIntentBehind() {
    let router = WorkspaceRouter()
    router.jump(.application("12"))
    router.jump(.draft("帮我改简历"))
    // 没去成就不留意图，免得登录后在看板上突然打开
    #expect(router.section == .home && router.openApplication == nil && router.chat == nil)
    router.update(account: "1")
    #expect(router.section == .home && router.openApplication == nil && router.chat == nil)
}

@MainActor @Test func jumpsCarryTheirIntentToTheRightSection() {
    let router = WorkspaceRouter()
    router.update(account: "1")
    router.jump(.materials(application: "12", session: nil))
    #expect(router.section == .jobs && router.openApplication == "12" && router.openMaterials == "")
    router.jump(.application("13"))
    #expect(router.openApplication == "13" && router.openMaterials == nil)
    router.jump(.dataset("5"))
    #expect(router.section == .datasets && router.openDataset == "5")
    router.jump(.editResume("9"))
    #expect(router.section == .resumes && router.editResumeID == "9")
    router.jump(.mockPractice(MockPracticePlan(back: "虚构科技", items: [])))
    #expect(router.section == .mock && router.mockPlan?.back == "虚构科技")
    router.jump(.job(.init(id: "3", applicationID: "12")))
    #expect(router.section == .jobs && router.openJob?.applicationID == "12")
    router.jump(.plans)
    #expect(router.plansPresented && router.plansTab == nil && router.section == .jobs)
    router.jump(.note(nil))
    #expect(router.section == .notes && router.openNote == "")
    router.jump(.askNote(.init(id: "9", label: "虚构科技后端二面", number: 2)))
    #expect(router.section == .assistant && router.chat?.note?.number == 2 && router.chat?.sessionID == nil)
}

@MainActor @Test func careerProfileClosesWhenLeavingAccount() {
    let router = WorkspaceRouter()
    router.update(account: "1")
    router.jump(.careerProfile)
    #expect(router.section == .account && router.careerProfile)
    router.select(.jobs)
    #expect(!router.careerProfile)
}

@MainActor @Test func reopeningAChatReloadsItAndDeletingGoesHome() throws {
    let router = WorkspaceRouter()
    router.update(account: "1")
    router.jump(.chat("s1"))
    let first = try #require(router.chat)
    router.jump(.chat("s1"))
    #expect(router.chat?.token != first.token && router.chat?.sessionID == "s1")
    router.chatDeleted("s2")
    #expect(router.section == .assistant && router.chat != nil)
    router.chatDeleted("s1")
    #expect(router.section == .home && router.chat == nil)
    router.jump(.draft(String(repeating: "字", count: 5000)))
    #expect(router.chat?.draft?.count == 4000 && router.chat?.sessionID == nil)
}

@MainActor @Test func switchingAccountsLeavesNothingBehind() {
    let router = WorkspaceRouter()
    router.update(account: "1")
    router.jump(.application("12")); router.jump(.dataset("5")); router.jump(.mockSession("m1")); router.jump(.editResume("9"))
    router.update(account: "1")
    #expect(router.section == .resumes, "同一个账号刷新资料不动页面")
    router.update(account: "2")
    #expect(router.section == .home && router.editResumeID == nil && router.openApplication == nil && router.openDataset == nil && router.mockSession == nil)
    router.jump(.chat("s1"))
    router.update(account: nil)
    #expect(router.section == .home && router.chat == nil)
}

@MainActor @Test func unsentFeedbackSurvivesAnExpiredSessionButNotAnotherAccount() {
    let router = WorkspaceRouter()
    router.update(account: "1")
    router.jump(.feedback)
    router.update(account: nil)
    #expect(router.feedbackShown, "登录失效不关反馈页")
    router.update(account: "1")
    #expect(router.feedbackShown, "同一个人重新登录，接着写")
    router.update(account: nil)
    router.update(account: "2")
    #expect(!router.feedbackShown)
    router.jump(.feedback)
    router.update(account: "3")
    #expect(!router.feedbackShown)
}

/// 首页：点小绘带着她那句话进新对话；添加岗位直接打开导入。
@MainActor @Test func homeOpensTalkAndJobImport() throws {
    let nudge = try JSONValue.object(["id": .string("12"), "topic": .string("t"), "sentence": .string("虚构的一句话"), "opening": .string("接着说")]).decoded(HomeNudge.self)
    let router = WorkspaceRouter()
    router.jump(.talk(nudge)); router.jump(.importJob)
    #expect(router.chat == nil && !router.openImport && router.section == .home)
    router.update(account: "1")
    router.jump(.talk(nudge))
    #expect(router.section == .assistant && router.chat?.sessionID == nil && router.chat?.nudge == nudge)
    router.jump(.talk(nil))
    #expect(router.chat?.nudge == nil)
    router.jump(.importJob)
    #expect(router.section == .jobs && router.openImport)
}
