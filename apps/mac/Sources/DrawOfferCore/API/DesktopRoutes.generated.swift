// 由 scripts/desktop-routes.py 从 upstream 后端源码生成，不要手改。
// 每行一个接口：方法、路径模板，问号后面是后端认识的查询参数。

extension DesktopRoutes {
    static let source = """
    GET /api/account/api-keys
    POST /api/account/api-keys
    DELETE /api/account/api-keys/{id}
    DELETE /api/account/avatar
    PUT /api/account/avatar
    GET /api/account/career-profile
    PUT /api/account/career-profile
    GET /api/account/career-profile/job-readiness
    POST /api/account/career-profile/read-resume
    PUT /api/account/contact-email
    GET /api/account/preferences
    PATCH /api/account/preferences
    GET /api/account/preferences/career.applications.stage_visibility
    PUT /api/account/preferences/career.applications.stage_visibility
    GET /api/account/profile
    PATCH /api/account/profile
    GET /api/account/user-profile
    PUT /api/account/user-profile
    POST /api/agent/actions/{token}
    GET /api/agent/cards/credit ? code reason
    GET /api/agent/cards/plans
    GET /api/agent/contexts ? limit prefix q search type
    GET /api/agent/model
    GET /api/agent/models
    GET /api/agent/proposals ? include_history resume_id session_id
    POST /api/agent/proposals/{token}/confirm
    POST /api/agent/proposals/{token}/reject
    GET /api/agent/readiness
    POST /api/agent/runs/{token}/cancel
    GET /api/agent/runs/{token}/events
    POST /api/agent/runs/{token}/steer
    GET /api/agent/runs/{token}/steer/{token}
    GET /api/agent/sessions
    POST /api/agent/sessions
    DELETE /api/agent/sessions/{token}
    GET /api/agent/sessions/{token}
    PATCH /api/agent/sessions/{token}
    GET /api/agent/sessions/{token}/active-run
    GET /api/agent/sessions/{token}/attachments
    POST /api/agent/sessions/{token}/attachments
    POST /api/agent/sessions/{token}/attachments/from-upload
    DELETE /api/agent/sessions/{token}/attachments/{token}
    GET /api/agent/sessions/{token}/attachments/{token}/file
    POST /api/agent/sessions/{token}/attachments/{token}/retry
    POST /api/agent/sessions/{token}/compact
    GET /api/agent/sessions/{token}/memory
    DELETE /api/agent/sessions/{token}/memory/blocks/{token}
    PUT /api/agent/sessions/{token}/memory/blocks/{token}
    GET /api/agent/sessions/{token}/memory/recorded
    POST /api/agent/sessions/{token}/messages
    POST /api/agent/sessions/{token}/messages/{index}/cards/{token}:resolve
    PUT /api/agent/sessions/{token}/messages/{index}/rating
    POST /api/agent/sessions/{token}/messages/{index}:edit
    POST /api/agent/sessions/{token}/messages/{index}:switch
    GET /api/agent/sessions/{token}/submissions/{token}
    GET /api/agent/suggestions ? wait
    GET /api/agent/tickets/{token}
    GET /api/announcements
    POST /api/announcements/read-all
    GET /api/announcements/unread-count
    DELETE /api/announcements/{token}
    GET /api/auth/capabilities
    GET /api/auth/default-avatar
    POST /api/auth/desktop/browser/exchange
    GET /api/auth/desktop/capabilities
    POST /api/auth/desktop/logout
    GET /api/auth/desktop/me
    POST /api/auth/desktop/refresh
    GET /api/billing/feature-prices
    GET /api/billing/invite-code
    GET /api/billing/invite-code/miniprogram-code
    POST /api/billing/invite-codes/check
    GET /api/billing/invite-rewards ? cursor limit
    GET /api/billing/ledger ? cursor direction limit merge
    GET /api/billing/orders/{token}
    GET /api/billing/plans
    GET /api/billing/promoter
    GET /api/billing/summary
    GET /api/community-groups
    GET /api/company-logos/{token}
    GET /api/datasets ? folder_id include_uploads
    POST /api/datasets
    GET /api/datasets/folders
    POST /api/datasets/folders
    DELETE /api/datasets/folders/{id} ? confirm_contents
    PATCH /api/datasets/folders/{id}
    GET /api/datasets/job-archives
    PUT /api/datasets/job-archives/{id}
    POST /api/datasets/move-batch
    DELETE /api/datasets/{id}
    GET /api/datasets/{id}
    PATCH /api/datasets/{id}
    GET /api/datasets/{id}/content
    PUT /api/datasets/{id}/file
    PATCH /api/datasets/{id}/folder
    POST /api/datasets/{id}/retry
    GET /api/datasets/{id}/source
    PUT /api/datasets/{id}/text
    POST /api/datasets/{id}/transcribe
    GET /api/events
    POST /api/feedback
    DELETE /api/interview-assets/{id}
    GET /api/interview-assets/{id}/content
    GET /api/interview-notes ? company cursor direction employment has_follow_up q round since sort source
    POST /api/interview-notes
    GET /api/interview-notes/companies ? direction employment has_follow_up q round since source
    GET /api/interview-notes/draft ? source_id source_type
    GET /api/interview-notes/favorites ? cursor
    POST /api/interview-notes/import
    GET /api/interview-notes/mine ? cursor status
    GET /api/interview-notes/sources
    GET /api/interview-notes/{id}
    DELETE /api/interview-notes/{id}/favorite
    PUT /api/interview-notes/{id}/favorite
    DELETE /api/interview-notes/{id}/like
    PUT /api/interview-notes/{id}/like
    GET /api/interview-notes/{id}/questions/{token}/my-answer
    POST /api/interview-notes/{id}/questions/{token}/my-answer
    GET /api/interview-notes/{id}/questions/{token}/related
    POST /api/interview-notes/{id}/withdraw
    GET /api/interview-overview ? timezone week_start
    GET /api/interview-sessions ? application_id cursor end_at limit reviewing start_at status
    DELETE /api/interview-sessions/{id}
    GET /api/interview-sessions/{id}
    PUT /api/interview-sessions/{id}
    PUT /api/interview-sessions/{id}/answer-plan
    POST /api/interview-sessions/{id}/asset-uploads
    GET /api/interview-sessions/{id}/asset-uploads/{hex}
    PUT /api/interview-sessions/{id}/asset-uploads/{hex}/chunks/{index}
    POST /api/interview-sessions/{id}/asset-uploads/{hex}/complete
    GET /api/interview-sessions/{id}/assets
    POST /api/interview-sessions/{id}/assets
    POST /api/interview-sessions/{id}/assets/attach
    DELETE /api/interview-sessions/{id}/assets/{id}
    POST /api/interview-sessions/{id}/cancel
    POST /api/interview-sessions/{id}/complete
    POST /api/interview-sessions/{id}/prep-items:generate
    POST /api/interview-sessions/{id}/record-topics
    POST /api/interview-sessions/{id}/record:structure
    POST /api/interview-sessions/{id}/reschedule
    PUT /api/interview-sessions/{id}/review-notes
    DELETE /api/interview-sessions/{id}/review-notes/{id}
    POST /api/interview-sessions/{id}/review:generate
    POST /api/interview-sessions/{id}/transcriptions/{id}:apply
    POST /api/interview-sessions/{id}/transcriptions/{id}:retry
    PUT /api/interview-sessions/{id}/written-questions
    PATCH /api/interview-sessions/{id}/written-questions/{id}
    POST /api/interview-sessions/{id}/written-questions:extract
    POST /api/interview-sessions/{id}/written-questions:judge
    GET /api/job-applications ? cursor keyword lifecycle_status limit phase stage_type status
    POST /api/job-applications
    DELETE /api/job-applications/{id}
    GET /api/job-applications/{id}
    PUT /api/job-applications/{id}
    POST /api/job-applications/{id}/close
    POST /api/job-applications/{id}/interview-sessions
    POST /api/job-applications/{id}/offer
    POST /api/job-applications/{id}/reopen
    POST /api/job-applications/{id}/stages
    GET /api/job-applications/{id}/study-sheet ? round
    POST /api/job-applications/{id}/terminate
    GET /api/job-applications/{id}/written-bank ? company season
    GET /api/job-applications/{id}/written-sheet
    GET /api/job-descriptions ? cursor keyword limit
    POST /api/job-descriptions
    GET /api/job-descriptions/company-logo ? name
    POST /api/job-descriptions/parse-draft
    DELETE /api/job-descriptions/{id}
    GET /api/job-descriptions/{id}
    PUT /api/job-descriptions/{id}
    GET /api/job-descriptions/{id}/logo ? v
    GET /api/job-descriptions/{id}/match ? resume_id
    POST /api/job-descriptions/{id}/match:analyze
    GET /api/job-matches/recommendations
    POST /api/job-matches/recommendations:ensure
    GET /api/job-pool ? city company_id company_ids cursor exclude_joined intent job_category keyword limit published_within recruitment_type seed sort with_match
    GET /api/job-pool/by-company ? city company_id company_ids exclude_joined intent job_category keyword page page_size published_within recruitment_type
    GET /api/job-pool/companies
    GET /api/job-pool/companies/page ? industry page page_size q sort
    GET /api/job-pool/companies/{id}
    GET /api/job-pool/count ? city company_id company_ids exclude_joined intent job_category keyword published_within recruitment_type
    GET /api/job-pool/filters ? include_companies
    GET /api/job-pool/match-scores ? id
    GET /api/job-pool/summary
    GET /api/job-pool/{id}
    POST /api/job-pool/{id}/join
    GET /api/job-pool/{id}/match
    GET /api/job-pool/{id}/similar ? limit
    GET /api/memory/atlas
    GET /api/memory/brief ? interview_session_id
    GET /api/memory/checkins ? interview_session_id
    POST /api/memory/checkins
    GET /api/memory/constraints
    POST /api/memory/constraints
    DELETE /api/memory/constraints/{token}
    POST /api/memory/disclosures
    GET /api/memory/feedback ? interview_session_id kinds mock_interview_id
    GET /api/memory/home
    POST /api/memory/home/disclosures
    GET /api/memory/home/graph
    GET /api/memory/match-evidence ? job_id resume_id
    GET /api/memory/outline ? job_id
    GET /api/memory/overview
    GET /api/memory/review-comparison ? interview_session_id mock_interview_id
    GET /api/memory/review-links ? interview_session_id
    GET /api/memory/review-repeats
    GET /api/memory/summary ? application_id days job_id limit
    GET /api/mock-interviews ? cursor job_application_id limit resume_id status
    POST /api/mock-interviews
    GET /api/mock-interviews/board
    GET /api/mock-interviews/experience-questions ? hook ref resume_id short
    GET /api/mock-interviews/home-hook ? topic
    GET /api/mock-interviews/import-targets
    POST /api/mock-interviews/imports
    GET /api/mock-interviews/overview
    GET /api/mock-interviews/review-context ? id kind
    GET /api/mock-interviews/speech-capability
    DELETE /api/mock-interviews/{uuid}
    GET /api/mock-interviews/{uuid}
    POST /api/mock-interviews/{uuid}/abandon
    PUT /api/mock-interviews/{uuid}/actions/{index}
    POST /api/mock-interviews/{uuid}/answer-mode
    POST /api/mock-interviews/{uuid}/answers
    POST /api/mock-interviews/{uuid}/finish
    PUT /api/mock-interviews/{uuid}/questions/{id}/judgement
    POST /api/mock-interviews/{uuid}/questions/{id}/re-evaluate
    GET /api/mock-interviews/{uuid}/questions/{id}/recording
    PUT /api/mock-interviews/{uuid}/questions/{id}/transcript
    DELETE /api/mock-interviews/{uuid}/recordings
    POST /api/mock-interviews/{uuid}/repeat
    POST /api/mock-interviews/{uuid}/reply:retry
    POST /api/mock-interviews/{uuid}/retry
    POST /api/mock-interviews/{uuid}/skip
    WEBSOCKET /api/mock-interviews/{uuid}/speech ? purpose question_id recognizer
    POST /api/mock-interviews/{uuid}/speech/playback
    POST /api/mock-interviews/{uuid}/transcripts:correct
    GET /api/notifications ? cursor
    GET /api/notifications/preferences
    PUT /api/notifications/preferences
    POST /api/notifications/read-all
    GET /api/notifications/unread-count
    DELETE /api/notifications/{token}
    POST /api/notifications/{token}/open
    POST /api/notifications/{token}/read
    GET /api/plugin-releases/current
    DELETE /api/resume-imports/{id}
    GET /api/resume-imports/{id}
    GET /api/resume-overview ? failed_cursor failed_limit
    GET /api/resume-templates
    GET /api/resume-templates/page ? page page_size styles use_cases
    GET /api/resume-templates/{id}
    GET /api/resumes
    POST /api/resumes
    GET /api/resumes/capacity
    POST /api/resumes/import
    DELETE /api/resumes/{id}
    GET /api/resumes/{id}
    PUT /api/resumes/{id}
    POST /api/resumes/{id}/apply-template
    POST /api/resumes/{id}/assets
    DELETE /api/resumes/{id}/assets/{file}
    GET /api/resumes/{id}/assets/{file}
    POST /api/resumes/{id}/copy
    PUT /api/resumes/{id}/default
    GET /api/resumes/{id}/guide
    PATCH /api/resumes/{id}/guide
    PUT /api/resumes/{id}/guide
    POST /api/resumes/{id}/guide/answer:extract
    POST /api/resumes/{id}/guide/experience:compose
    POST /api/resumes/{id}/guide/materials:compose
    POST /api/resumes/{id}/guide/portrait:fill
    POST /api/resumes/{id}/guide/profile:compose
    POST /api/resumes/{id}/guide/skills:compose
    POST /api/resumes/{id}/guide/writes
    GET /api/resumes/{id}/pdf ? lock_version
    DELETE /api/resumes/{id}/share
    GET /api/resumes/{id}/share
    PATCH /api/resumes/{id}/share
    POST /api/resumes/{id}/share ? request
    PUT /api/resumes/{id}/thumbnail
    POST /api/uploads
    DELETE /api/uploads/{hex}
    GET /api/uploads/{hex}
    PUT /api/uploads/{hex}/chunks/{index}
    POST /api/uploads/{hex}/complete
    POST /api/written-papers
    GET /api/written-papers/sessions/{token}
    POST /api/written-papers/sessions/{token}/withdraw
    GET /api/xiaohui/home/nudge
    POST /api/xiaohui/home/nudges/{token}/open
    POST /api/xiaohui/home/stacks/open
    """
}
