import HeraBase

/// The page "Where your data lives". Follows the app's two stores: one stays on the device, one syncs what you typed.
public enum DataPlaces {
    public static var title: String { tr("Where your data lives", "Wo deine Daten liegen") }

    public static var intro: String {
        tr("You need no account, and nobody at Binisoft can see your health data.",
           "Du brauchst kein Konto, und niemand bei Binisoft kann deine Gesundheitsdaten sehen.")
    }

    private static let everyone: [GuideTip] = [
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
            "Your chats stay on this device, not in iCloud and in no backup. Online answers are off until you switch them on. Hera then asks first and tells you what will be sent.",
            "Deine Chats bleiben auf diesem Gerät, nicht in der iCloud und in keinem Backup. Online-Antworten sind aus, bis du sie einschaltest. Dann fragt Hera zuerst und sagt dir, was gesendet wird."),
        tip("person.2", "People you share with", "Menschen, mit denen du teilst",
            "Off until you invite somebody and choose what they see. Your device locks the numbers, only their Hera can open them.",
            "Aus, bis du jemanden einlädst und auswählst, was die Person sieht. Dein Gerät verschließt die Werte, nur ihre Hera kann sie öffnen."),
        tip("applewatch", "Your Apple Watch", "Deine Apple Watch",
            "Your iPhone sends it your results directly, without iCloud. If you allow Apple Health there too, the watch works out your night itself. It stays on your watch and your iPhone.",
            "Dein iPhone schickt ihr deine Ergebnisse direkt, ohne iCloud. Erlaubst du Apple Health auch dort, rechnet die Uhr deine Nacht selbst aus. Sie bleibt auf deiner Uhr und deinem iPhone."),
        tip("sun.horizon", "The message about your night", "Die Mitteilung zu deiner Nacht",
            "Your iPhone makes it itself and sends it nowhere, only your watch shows it too. Its numbers can stand on your lock screen. You can switch it off or hide them.",
            "Dein iPhone macht sie selbst und schickt sie nirgendwohin, nur deine Uhr zeigt sie auch. Die Zahlen können auf dem Sperrbildschirm stehen. Du kannst sie ausschalten oder die Zahlen verbergen."),
        tip("laptopcomputer", "Your Mac", "Dein Mac",
            "A Mac can't read Apple Health. If you switch the link on, your iPhone sends it the finished numbers over your own Wi-Fi, without iCloud.",
            "Ein Mac kann Apple Health nicht lesen. Schaltest du die Verbindung ein, schickt ihm dein iPhone die fertigen Zahlen über dein eigenes WLAN, ohne iCloud."),
    ]

    /// Only for people who have another one of our apps.
    static let sharedFolder = tip("square.grid.2x2", "Your other Binisoft apps", "Deine anderen Binisoft-Apps",
        "They all share a folder on this device. Hera reads their day files there and leaves what her widgets show, and for the apps for training and food her scores of the last two weeks. You can switch that off.",
        "Sie teilen sich einen Ordner auf diesem Gerät. Hera liest dort ihre Tagesdateien und legt ab, was ihre Widgets zeigen, und für die Apps für Training und Essen ihre Scores der letzten zwei Wochen. Das kannst du ausschalten.")

    public static var facts: [GuideTip] { SiblingApps.known.isEmpty ? everyone : everyone + [sharedFolder] }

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
