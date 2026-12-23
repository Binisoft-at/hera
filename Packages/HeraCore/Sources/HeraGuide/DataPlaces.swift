import HeraBase

/// The page "Where your data lives". Follows the app's two stores: one stays on the device, one syncs what you typed.
public enum DataPlaces {
    public static var title: String { tr("Where your data lives", "Wo deine Daten liegen") }

    public static var intro: String {
        tr("Hera has no server and no account. Nobody at Binisoft can see your health data.",
           "Hera hat keinen Server und kein Konto. Niemand bei Binisoft kann deine Gesundheitsdaten sehen.")
    }

    public static let facts: [GuideTip] = [
        tip("iphone", "Health data: only on this device", "Gesundheitsdaten: nur auf diesem Gerät",
            "Everything from Apple Health and every score made from it stays here. None of it goes to iCloud, and it is left out of device backups.",
            "Alles aus Apple Health und jeder Wert daraus bleibt hier. Nichts davon geht in die iCloud, und in Geräte-Backups ist es nicht enthalten."),
        tip("cross.case", "Lab reports: only on this device", "Laborbefunde: nur auf diesem Gerät",
            "The values are stored here and not in iCloud. If you allowed Claude, it gets the names of tests Hera doesn't know, never a result. Export your reports before you change your iPhone.",
            "Die Werte liegen hier und nicht in der iCloud. Hast du Claude erlaubt, bekommt es die Namen von Tests, die Hera nicht kennt, aber nie ein Ergebnis. Exportier deine Befunde, bevor du dein iPhone wechselst."),
        tip("icloud", "What you type: in your iCloud", "Was du einträgst: in deiner iCloud",
            "Journal answers, the morning check-in, programs, goals and settings sync through your own private iCloud between your devices.",
            "Antworten im Journal, deine Angaben am Morgen, Programme, Ziele und Einstellungen gleichen sich über deine eigene private iCloud ab."),
        tip("bubble.left.and.bubble.right", "Talks with Hera Buddy: on this device", "Gespräche mit Hera Buddy: auf diesem Gerät",
            "Answers are made on your device. Online answers are off until you switch them on. Hera then asks first and tells you what will be sent.",
            "Antworten entstehen auf deinem Gerät. Online-Antworten sind aus, bis du sie einschaltest. Dann fragt Hera zuerst und sagt dir, was gesendet wird."),
        tip("applewatch", "Your Apple Watch", "Deine Apple Watch",
            "Your iPhone sends it today's results directly, without iCloud.",
            "Dein iPhone schickt ihr die Ergebnisse von heute direkt, ohne iCloud."),
        tip("sun.horizon", "The message about your night", "Die Mitteilung zu deiner Nacht",
            "Your iPhone makes it itself and sends it nowhere, only your watch shows it too. Its numbers can stand on your lock screen. You can switch it off or hide them.",
            "Dein iPhone macht sie selbst und schickt sie nirgendwohin, nur deine Uhr zeigt sie auch. Die Zahlen können auf dem Sperrbildschirm stehen. Du kannst sie ausschalten oder die Zahlen verbergen."),
        tip("laptopcomputer", "Your Mac", "Dein Mac",
            "A Mac can't read Apple Health. If you switch the link on, your iPhone sends it the finished numbers over your own Wi-Fi, without iCloud.",
            "Ein Mac kann Apple Health nicht lesen. Schaltest du die Verbindung ein, schickt ihm dein iPhone die fertigen Zahlen über dein eigenes WLAN, ohne iCloud."),
        tip("square.grid.2x2", "Your other Binisoft apps", "Deine anderen Binisoft-Apps",
            "They leave small day files in a shared folder on this device. Hera only reads them. Her own share is what her widgets show: today's scores and your plan.",
            "Sie legen kleine Tagesdateien in einen gemeinsamen Ordner auf diesem Gerät. Hera liest sie nur. Von ihr liegt dort, was ihre Widgets zeigen: deine Scores von heute und dein Plan."),
    ]

    public static let control: [GuideTip] = [
        tip("hand.raised", "Stop reading", "Lesen beenden",
            "Settings → Privacy & Security → Health → Hera. From then on Hera gets nothing new.",
            "Einstellungen → Datenschutz & Sicherheit → Health → Hera. Ab dann bekommt Hera nichts Neues mehr."),
        tip("trash", "Delete everything", "Alles löschen",
            "If you delete the app, everything on this device is gone. Synced entries can be removed in the iCloud settings.",
            "Löschst du die App, ist alles auf diesem Gerät weg. Abgeglichene Einträge entfernst du in den iCloud-Einstellungen."),
        tip("arrow.triangle.2.circlepath.iphone", "A new iPhone", "Ein neues iPhone",
            "Transfer Apple Health to it with your iCloud or an encrypted backup. Hera then reads your history again.",
            "Nimm Apple Health über deine iCloud oder ein verschlüsseltes Backup mit. Dann liest Hera deinen Verlauf neu ein."),
    ]

    public static let sources: [GuideSource] = [.appleHealthPrivacy, .appleReviewRules]
}
