import SwiftUI
import HeraCore
struct Stub: View { var body: some View { Text(verbatim: "…") } }
struct HomeView: View { var body: some View { Stub() } }
struct JournalView: View { var body: some View { Stub() } }
struct FitnessView: View { var body: some View { Stub() } }
struct BiologyView: View { var body: some View { Stub() } }
struct MetricDetailView: View { let metric: MetricID; var body: some View { Stub() } }
struct AllMetricsView: View { var body: some View { Stub() } }
struct ProgramsView: View { var body: some View { Stub() } }
struct ProgramDetailView: View { let key: String; var body: some View { Stub() } }
struct BiomarkersView: View { var body: some View { Stub() } }
struct BiomarkerDetailView: View { let id: String; var body: some View { Stub() } }
struct LabReportView: View { let id: UUID; var body: some View { Stub() } }
struct ConfidenceView: View { var body: some View { Stub() } }
struct WorkoutDetailView: View { let id: UUID; var body: some View { Stub() } }
struct InsightsView: View { var body: some View { Stub() } }
struct AppsView: View { var body: some View { Stub() } }
struct GuideView: View { var body: some View { Stub() } }
struct CreateView: View { var body: some View { Stub() } }
struct BuddyChatView: View { let question: String?; var body: some View { Stub() } }
struct ImportView: View { let start: ImportStart; var body: some View { Stub() } }
struct SettingsView: View { var body: some View { Stub() } }
struct CheckInView: View { var body: some View { Stub() } }
struct DayPickerView: View { var body: some View { Stub() } }
struct MeasurementEditor: View { let metric: MetricID?; var body: some View { Stub() } }
struct FactorEditor: View { let id: String?; var body: some View { Stub() } }
struct JournalSetupView: View { var body: some View { Stub() } }
struct GoalEditor: View { let key: String?; var body: some View { Stub() } }
struct ExperimentEditor: View { let key: String?; var body: some View { Stub() } }
struct SessionPlayer: View { let start: SessionStart; var body: some View { Stub() } }
struct LabScanView: View { var body: some View { Stub() } }
struct QuestionnaireView: View { var body: some View { Stub() } }
struct ArrangeHomeView: View { var body: some View { Stub() } }
struct MetricGroupEditor: View { let id: UUID?; var body: some View { Stub() } }
struct WelcomeView: View { var body: some View { Stub() } }
struct AskHeraBar: View { var body: some View { Stub() } }
extension View { func buddyOverlay() -> some View { self } }
