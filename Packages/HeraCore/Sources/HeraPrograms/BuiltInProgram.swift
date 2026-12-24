import Foundation
import HeraBase

/// Programs that come with the app. Written in the same format as every imported file, and read by the same importer.
/// They are for healthy adults, start easy and promise little. The source of each stands in its `note`.
public enum BuiltInProgram: String, CaseIterable, Identifiable, Sendable {
    case betterSleep, zone2, norwegian, morningLight, caffeineReset, stressDown, strength, moveMore

    public var id: String { rawValue }

    /// The Hera file of the program, for reading and for "Change it with another AI".
    public func csv(german: Bool) -> String {
        let text = self == .strength && !SiblingApps.knows(.george) ? table.replacing(Self.logInGeorge, with: Self.recordStrength) : table
        return TwoLanguages.resolve(text, german: german)
    }

    /// The program in one language. nil never happens; a test reads all of them.
    public func program(german: Bool) -> Program? { HeraFileImporter.read(csv(german: german)).file.programs.first }

    /// The program with everything that belongs to it, such as its journal questions.
    public func file(german: Bool) -> HeraFile { HeraFileImporter.read(csv(german: german)).file }

    private var table: String {
        switch self {
        case .betterSleep: Self.betterSleepTable
        case .zone2: Self.zone2Table
        case .norwegian: Self.norwegianTable
        case .morningLight: Self.morningLightTable
        case .caffeineReset: Self.caffeineTable
        case .stressDown: Self.stressTable
        case .strength: Self.strengthTable
        case .moveMore: Self.moveTable
        }
    }

    // Behavioural treatment for insomnia (AASM guideline, Edinger et al. 2021) is the source of: same wake time, bed only for sleep,
    // get up when awake. Caffeine: Gardiner et al. 2023, about nine hours for one strong coffee.
    private static let betterSleepTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,style,note
    program,better-sleep,"{{Better sleep in 14 days|Besser schlafen in 14 Tagen}}","{{One small change every few days, and a calm end to each day. Two weeks are enough to notice a first difference; a habit needs longer.|Alle paar Tage eine kleine Änderung, und jeden Tag ein ruhiges Ende. Zwei Wochen reichen für einen ersten Unterschied, eine Gewohnheit braucht länger.}}","{{Fall asleep more easily and wake up at the same time.|Leichter einschlafen und immer zur gleichen Zeit aufwachen.}}",Hera,14 days,tomorrow,{{en|de}},meditative,"Edinger et al. 2021, J Clin Sleep Med 17(2); Gardiner et al. 2023, Sleep Med Rev 69"

    type,key,title,text,days,time,count
    habit,same-wake-time,"{{Get up at your usual time|Zur gewohnten Zeit aufstehen}}","{{On the weekend too, at most an hour later. It is the strongest signal for your body clock.|Auch am Wochenende, höchstens eine Stunde später. Das ist das stärkste Zeichen für deine innere Uhr.}}",daily,wake,
    habit,light-early,"{{Ten minutes of daylight|Zehn Minuten Tageslicht}}","{{Outside, in the first hour. Clouds are fine.|Draußen, in der ersten Stunde. Wolken machen nichts.}}",day 3-14,wake+30,
    habit,last-coffee,"{{Last coffee|Letzter Kaffee}}","{{About nine hours before bed, and earlier after several cups. Decaf is fine.|Etwa neun Stunden vor dem Schlafen, nach mehreren Tassen früher. Koffeinfrei geht immer.}}",day 5-14,bed-540,
    habit,dim-light,"{{Lights low, screens away|Licht dimmen, Bildschirme weg}}","{{The last hour belongs to you.|Die letzte Stunde gehört dir.}}",day 7-14,bed-60,
    reminder,cool-room,"{{Air the bedroom|Schlafzimmer lüften}}","{{About 16 to 19 degrees suit most people.|Etwa 16 bis 19 Grad passen für die meisten.}}",daily,bed-90,
    card,start,"{{How this works|So geht es}}","{{You don't have to do anything perfectly. Start with two things: the same time in the morning and a calm quarter of an hour at night. The rest comes in the next days. If you have been sleeping badly for more than three months, talk to your doctor: there is a good treatment without pills.|Du musst nichts perfekt machen. Beginne mit zwei Dingen: morgens die gleiche Zeit und abends eine ruhige Viertelstunde. Der Rest kommt in den nächsten Tagen. Wenn du länger als drei Monate schlecht schläfst, sprich mit deiner Ärztin: Es gibt eine gute Behandlung ohne Tabletten.}}",day 1,,
    card,awake,"{{Awake at night?|Nachts wach?}}","{{Waking up is normal. If you lie awake for what feels like twenty minutes, get up, sit in low light, read something dull. Go back when you are sleepy. Turn the clock away.|Aufwachen ist normal. Wenn du gefühlt zwanzig Minuten wach liegst, steh auf, setz dich ins gedämpfte Licht, lies etwas Langweiliges. Geh zurück, wenn du müde bist. Dreh die Uhr weg.}}",day 4,,
    card,bed-for-sleep,"{{The bed is for sleeping|Das Bett ist zum Schlafen}}","{{No work, no series, no phone in bed. Then your body learns again: bed means sleep.|Keine Arbeit, keine Serie, kein Handy im Bett. So lernt dein Körper wieder: Bett heißt schlafen.}}",day 8,,
    card,alcohol,"{{Wine and sleep|Wein und Schlaf}}","{{Alcohol makes you sleepy, but the second half of the night gets lighter. Compare a night with and one without in Hera.|Alkohol macht müde, aber die zweite Nachthälfte wird leichter. Vergleich in Hera eine Nacht mit und eine ohne.}}",day 11,,
    card,end,"{{Two weeks done|Zwei Wochen geschafft}}","{{Look at your last nights. Keep the two habits that helped most and drop the rest.|Schau dir deine letzten Nächte an. Behalte die zwei Gewohnheiten, die am meisten geholfen haben, und lass den Rest.}}",day 14,,

    type,key,title,text,say,kind,days,time,sound,bell
    session,wind-down,"{{Fall asleep calmly|Ruhig einschlafen}}","{{Lie down. Put the phone out of reach, the voice is enough.|Leg dich hin. Leg das Handy weg, die Stimme reicht.}}","{{Good evening. [pause 2s] Lie down so that you are comfortable. [pause 4s] The day is over. Whatever is still open can wait until tomorrow. [pause 5s]|Guten Abend. [pause 2s] Leg dich so hin, dass es bequem ist. [pause 4s] Der Tag ist vorbei. Was noch offen ist, hat Zeit bis morgen. [pause 5s]}}",audio,daily,bed-15,rain,

    type,title,say,kind,duration,breath,style
    step,"{{Slow breath|Langsamer Atem}}","{{Breathe in through your nose. Breathe out a little longer than in. No effort.|Atme durch die Nase ein. Atme etwas länger aus als ein. Ohne Anstrengung.}}",breathe,3m,4-0-6-0,
    step,"{{Through the body|Durch den Körper}}","{{Feel your forehead. Let it become smooth. [pause 6s] Your jaw. Let it hang. [pause 6s] Your shoulders sink into the bed. [pause 8s] Your arms are heavy. [pause 8s] Your belly rises and falls by itself. [pause 8s] Your legs are heavy. [pause 8s] Your feet are warm. [pause 10s]|Spür deine Stirn. Lass sie glatt werden. [pause 6s] Dein Kiefer. Lass ihn locker. [pause 6s] Deine Schultern sinken ins Bett. [pause 8s] Deine Arme sind schwer. [pause 8s] Dein Bauch hebt und senkt sich von selbst. [pause 8s] Deine Beine sind schwer. [pause 8s] Deine Füße sind warm. [pause 10s]}}",audio,,,
    step,"{{Good night|Gute Nacht}}","{{You don't have to do anything any more. [pause 5s] If a thought comes, let it pass like a car outside. [pause 12s] Good night.|Du musst nichts mehr tun. [pause 5s] Wenn ein Gedanke kommt, lass ihn vorbeifahren wie ein Auto draußen. [pause 12s] Gute Nacht.}}",audio,,,sleepy

    type,key,title,metric,compare,value,per,count,if,then,text
    target,enough-sleep,"{{Seven hours of sleep|Sieben Stunden Schlaf}}",timeAsleep,>=,7h,day,5,,,
    target,rhythm,"{{A steady rhythm|Ein fester Rhythmus}}",sleepRegularity,>=,75,week,,,,
    rule,short-night,,,,,,,sleepBank < -4,shift wind-down by -30m; shift dim-light by -30m,"{{Go to bed half an hour earlier today.|Geh heute eine halbe Stunde früher ins Bett.}}"

    type,key,title,kind,time
    factor,screens-in-bed,"{{Screen in bed?|Bildschirm im Bett?}}",toggle,night
    """

    // 150 to 300 minutes of moderate movement a week: WHO guideline 2020. The talk test marks the border of zone 2 well enough without a lab.
    private static let zone2Table = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,style,note
    program,zone-2-base,"{{Zone 2 base|Zone-2-Grundlage}}","{{Three to four easy sessions a week that you could talk through. Walk uphill, ride, run or row, as you like.|Drei bis vier lockere Einheiten pro Woche, bei denen du reden kannst. Bergauf gehen, Rad fahren, laufen oder rudern, wie du magst.}}","{{More endurance with little strain.|Mehr Ausdauer mit wenig Belastung.}}",Hera,8 weeks,monday,{{en|de}},calm,"WHO guidelines on physical activity and sedentary behaviour, 2020"

    type,key,title,text,week,kind
    phase,start,"{{Get going|In Gang kommen}}","{{Short enough that you want to go again.|So kurz, dass du gern wieder gehst.}}",1-3,
    phase,longer,"{{Longer|Länger}}","{{The easy pace stays, the time grows.|Das Tempo bleibt locker, die Zeit wächst.}}",4-7,
    phase,review,"{{Look back|Zurückschauen}}",,8,
    week,,"{{Easy week|Leichte Woche}}","{{Your body adapts while you rest.|Dein Körper passt sich an, während du dich erholst.}}",4,easy
    week,,"{{Test week|Testwoche}}","{{Repeat the test of the first week.|Wiederhol den Test der ersten Woche.}}",8,test

    type,key,title,text,kind,intensity,week,days,duration,optional
    session,zone-2,"{{Easy session|Lockere Einheit}}","{{Whole sentences are possible, singing isn't. If you have to breathe through your mouth all the time, slow down.|Ganze Sätze gehen, singen nicht. Wenn du ständig durch den Mund atmen musst, mach langsamer.}}",cardio,zone2,1-2,tue;thu;sat,30m,
    session,zone-2,"{{Easy session|Lockere Einheit}}","{{Whole sentences are possible, singing isn't.|Ganze Sätze gehen, singen nicht.}}",cardio,zone2,3,tue;thu;sat,40m,
    session,zone-2,"{{Easy session|Lockere Einheit}}","{{A light week. Enjoy it.|Eine leichte Woche. Genieß sie.}}",cardio,zone2,4,tue;sat,30m,
    session,zone-2,"{{Easy session|Lockere Einheit}}","{{Whole sentences are possible, singing isn't.|Ganze Sätze gehen, singen nicht.}}",cardio,zone2,5-7,tue;thu,45m,
    session,zone-2,"{{Easy session|Lockere Einheit}}","{{A light week before the test.|Eine leichte Woche vor dem Test.}}",cardio,zone2,8,tue,40m,
    session,long,"{{Long and easy|Lang und locker}}","{{The most important hour of the week. Bring water.|Die wichtigste Stunde der Woche. Nimm Wasser mit.}}",cardio,zone2,5-7,sat,60m,
    session,extra-walk,"{{A walk on top|Ein Spaziergang dazu}}","{{Only if you feel like it.|Nur, wenn du Lust hast.}}",walking,easy,,mon,30m,yes

    type,key,title,text,days,duration,kind
    test,steady-test,"{{Test: 30 steady minutes|Test: 30 gleichmäßige Minuten}}","{{Same route, same pace that you can talk at. Note your average heart rate. In week 8 you do it again.|Gleiche Strecke, gleiches Tempo, bei dem du reden kannst. Schreib deinen Durchschnittspuls auf. In Woche 8 machst du es noch einmal.}}",day 5/54,30m,cardio
    card,what-is-zone-2,"{{What is zone 2?|Was ist Zone 2?}}","{{The pace you could keep for hours. It feels too easy, and that is right: this is how your body learns to use oxygen well. The talk test is as good as a watch here.|Das Tempo, das du stundenlang halten könntest. Es fühlt sich zu leicht an, und das ist richtig: So lernt dein Körper, Sauerstoff gut zu nutzen. Der Rede-Test ist hier so gut wie eine Uhr.}}",day 1,,
    card,too-fast,"{{Most people go too fast|Die meisten sind zu schnell}}","{{If your pulse climbs in the last ten minutes at the same pace, you started too fast. Slower is not a step back.|Wenn dein Puls in den letzten zehn Minuten bei gleichem Tempo steigt, bist du zu schnell gestartet. Langsamer ist kein Rückschritt.}}",day 10,,
    card,done,"{{Eight weeks|Acht Wochen}}","{{Compare the two tests: a lower heart rate at the same pace means more endurance. Next you could add one hard session a week, for example with the 4x4 program.|Vergleich die zwei Tests: weniger Puls bei gleichem Tempo heißt mehr Ausdauer. Als Nächstes passt eine harte Einheit pro Woche dazu, zum Beispiel mit dem 4x4-Programm.}}",day 56,,

    type,session,kind,title,duration
    step,steady-test,timer,"{{30 minutes, steady|30 Minuten, gleichmäßig}}",30m

    type,key,title,metric,compare,value,per,week,if,then,text
    target,easy-minutes,"{{Easy minutes|Lockere Minuten}}",zones23Minutes,>=,1h 30m,week,1-3,,,
    target,easy-week-minutes,"{{Easy minutes|Lockere Minuten}}",zones23Minutes,>=,1h,week,4/8,,,
    target,more-easy-minutes,"{{Easy minutes|Lockere Minuten}}",zones23Minutes,>=,2h 30m,week,5-7,,,
    rule,tired,,,,,,,recovery < 34,shorten workouts by 50%,"{{Half the time is enough today. It still counts.|Heute reicht die halbe Zeit. Sie zählt trotzdem.}}"
    rule,short-night,,,,,,,timeAsleep < 5h 30m,move long to tomorrow,"{{The long one is nicer after a good night.|Die lange Einheit ist nach einer guten Nacht schöner.}}"
    """

    // Helgerud et al. 2007: four times four minutes at 90 to 95 % of the highest heart rate, three minutes easy between, raised VO2max
    // by about 7 % in eight weeks with three sessions a week. A starter begins with two rounds, once a week.
    // The targets count half of each round: the pulse needs about two minutes to get up there.
    private static let norwegianTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,style,note
    program,norwegian-4x4,"{{Norwegian 4x4, starter|Norwegisches 4x4, Einstieg}}","{{Four minutes hard, three minutes easy. You begin with two rounds and get to four. Everything else in the week stays easy.|Vier Minuten hart, drei Minuten locker. Du beginnst mit zwei Runden und kommst auf vier. Alles andere in der Woche bleibt locker.}}","{{A higher VO₂max.|Eine höhere VO₂max.}}",Hera,6 weeks,monday,{{en|de}},motivational,"Helgerud et al. 2007, Med Sci Sports Exerc 39(4)"

    type,key,title,text,kind,intensity,week,days,duration
    session,intervals,"{{4x4, two rounds|4x4, zwei Runden}}","{{Uphill walking, running, cycling or rowing. Hard means: you can say single words, no sentences.|Bergauf gehen, laufen, Rad fahren oder rudern. Hart heißt: einzelne Wörter gehen, Sätze nicht.}}",cardio,hard,1-2,wed,
    session,easy-ride,"{{Easy 40 minutes|Lockere 40 Minuten}}","{{You can talk in whole sentences.|Du kannst in ganzen Sätzen reden.}}",cardio,zone2,,mon;sat,40m

    type,session,title,say,kind,duration,group,rounds,intensity
    step,intervals,"{{Warm up|Aufwärmen}}","{{Ten minutes easy. Get a little faster at the end.|Zehn Minuten locker. Werde am Ende etwas schneller.}}",timer,10m,,,zone2
    step,intervals,"{{Four minutes hard|Vier Minuten hart}}","{{Go. Start calmer than you want to. The last minute decides.|Los. Beginne ruhiger, als du willst. Die letzte Minute zählt.}}",timer,4m,a,2,zone4
    step,intervals,"{{Three minutes easy|Drei Minuten locker}}","{{Easy now. Keep moving.|Jetzt locker. Bleib in Bewegung.}}",rest,3m,a,,zone1
    step,intervals,"{{Cool down|Ausklingen}}","{{Done. Five easy minutes.|Geschafft. Fünf lockere Minuten.}}",timer,5m,,,zone1

    type,key,title,text,kind,intensity,week,days,duration
    session,intervals,"{{4x4, three rounds|4x4, drei Runden}}","{{Every round as fast as the first. If the last one is slower, start calmer next time.|Jede Runde so schnell wie die erste. Wenn die letzte langsamer ist, beginne beim nächsten Mal ruhiger.}}",cardio,hard,3-4,wed,

    type,session,title,say,kind,duration,group,rounds,intensity
    step,intervals,"{{Warm up|Aufwärmen}}","{{Ten minutes easy. Get a little faster at the end.|Zehn Minuten locker. Werde am Ende etwas schneller.}}",timer,10m,,,zone2
    step,intervals,"{{Four minutes hard|Vier Minuten hart}}","{{Go. Find your pace in the first minute.|Los. Finde in der ersten Minute dein Tempo.}}",timer,4m,a,3,zone4
    step,intervals,"{{Three minutes easy|Drei Minuten locker}}","{{Easy now. Keep moving.|Jetzt locker. Bleib in Bewegung.}}",rest,3m,a,,zone1
    step,intervals,"{{Cool down|Ausklingen}}","{{Done. Five easy minutes.|Geschafft. Fünf lockere Minuten.}}",timer,5m,,,zone1

    type,key,title,text,kind,intensity,week,days,duration
    session,intervals,"{{4x4, all four rounds|4x4, alle vier Runden}}","{{The full session. 16 hard minutes, no more are needed.|Die ganze Einheit. 16 harte Minuten, mehr braucht es nicht.}}",cardio,hard,5-6,wed,

    type,session,title,say,kind,duration,group,rounds,intensity
    step,intervals,"{{Warm up|Aufwärmen}}","{{Ten minutes easy. Get a little faster at the end.|Zehn Minuten locker. Werde am Ende etwas schneller.}}",timer,10m,,,zone2
    step,intervals,"{{Four minutes hard|Vier Minuten hart}}","{{Go. Calm and strong.|Los. Ruhig und kräftig.}}",timer,4m,a,4,zone4
    step,intervals,"{{Three minutes easy|Drei Minuten locker}}","{{Easy now. Keep moving.|Jetzt locker. Bleib in Bewegung.}}",rest,3m,a,,zone1
    step,intervals,"{{Cool down|Ausklingen}}","{{Done. Five easy minutes.|Geschafft. Fünf lockere Minuten.}}",timer,5m,,,zone1

    type,key,title,text,days
    card,before,"{{Before you start|Bevor du beginnst}}","{{This program is for you if you can walk briskly for 40 minutes without trouble. If you have a heart condition, get chest pain or dizziness when you exercise, are pregnant or haven't moved for years, ask your doctor first. Stop when something hurts.|Dieses Programm passt, wenn du 40 Minuten zügig gehen kannst. Wenn du eine Herzkrankheit hast, beim Sport Brustschmerzen oder Schwindel bekommst, schwanger bist oder dich jahrelang nicht bewegt hast, frag zuerst deine Ärztin. Hör auf, wenn etwas weh tut.}}",day 1
    card,how-hard,"{{How hard is hard?|Wie hart ist hart?}}","{{Your heart rate reaches about nine tenths of its maximum only after two minutes. Don't chase it at the start. You should finish and think: one more round would have been possible.|Dein Puls erreicht etwa neun Zehntel seines Maximums erst nach zwei Minuten. Jag ihm am Anfang nicht nach. Am Ende solltest du denken: Eine Runde wäre noch gegangen.}}",day 3
    card,after,"{{Six weeks|Sechs Wochen}}","{{Look at your VO₂max in Hera. It changes slowly, one or two points are a good result. One 4x4 a week keeps it.|Schau dir deine VO₂max in Hera an. Sie ändert sich langsam, ein bis zwei Punkte sind ein gutes Ergebnis. Ein 4x4 pro Woche hält sie.}}",day 42

    type,key,title,metric,compare,value,per,week,if,then,text
    target,hard-minutes-2,"{{Hard minutes|Harte Minuten}}",zones45Minutes,>=,4m,week,1-2,,,
    target,hard-minutes-3,"{{Hard minutes|Harte Minuten}}",zones45Minutes,>=,6m,week,3-4,,,
    target,hard-minutes-4,"{{Hard minutes|Harte Minuten}}",zones45Minutes,>=,8m,week,5-6,,,
    rule,tired,,,,,,,recovery < 34,replace intervals with easy-ride,"{{Hard sessions only help when you are rested.|Harte Einheiten bringen nur etwas, wenn du erholt bist.}}"
    rule,not-quite,,,,,,,recovery < 50,shorten intervals by 25%,"{{One round less is enough today.|Heute reicht eine Runde weniger.}}"
    rule,short-night,,,,,,,timeAsleep < 6h,move intervals to tomorrow,"{{Tomorrow it will feel easier.|Morgen fällt es dir leichter.}}"
    """

    // At least 250 lux of daylight-like light at the eye by day: Brown et al. 2022. Outside there is more than that even under clouds.
    private static let morningLightTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,style,note
    program,morning-light,"{{Morning light and calm|Morgenlicht und Ruhe}}","{{Fifteen minutes before the day begins: light, breath, one sentence.|Fünfzehn Minuten, bevor der Tag beginnt: Licht, Atem, ein Satz.}}","{{A clear start and a steadier body clock.|Ein klarer Start und eine stabilere innere Uhr.}}",Hera,14 days,tomorrow,{{en|de}},calm,"Brown et al. 2022, PLoS Biol 20(3)"

    type,key,title,text,days,time,optional
    habit,light,"{{Ten minutes outside|Zehn Minuten hinaus}}","{{Balcony, garden or the way to the bus. No sunglasses, never look into the sun. Clouds are fine.|Balkon, Garten oder der Weg zum Bus. Ohne Sonnenbrille, nie in die Sonne schauen. Wolken machen nichts.}}",daily,wake+20,
    habit,phone-later,"{{Phone after the light|Handy erst nach dem Licht}}","{{News can wait for twenty minutes.|Nachrichten können zwanzig Minuten warten.}}",day 4-14,wake,
    habit,one-sentence,"{{One sentence|Ein Satz}}","{{What would make today a good day?|Was würde heute zu einem guten Tag machen?}}",day 7-14,wake+35,yes
    card,why-light,"{{Why light?|Warum Licht?}}","{{Your eyes tell your body when the day begins. A cloudy morning outside is ten times brighter than a lit room. An early start of the day is linked with getting sleepy in time in the evening.|Deine Augen sagen dem Körper, wann der Tag beginnt. Ein trüber Morgen draußen ist zehnmal so hell wie ein beleuchtetes Zimmer. Ein früher Tagesbeginn hängt damit zusammen, dass du abends rechtzeitig müde wirst.}}",day 1,,
    card,winter,"{{Dark outside?|Draußen dunkel?}}","{{Then turn on all lights now and go out at the first light, or at lunch. Later is better than not at all.|Dann mach jetzt alle Lichter an und geh hinaus, sobald es hell wird, oder zu Mittag. Später ist besser als gar nicht.}}",day 5,,
    card,after,"{{Two weeks of light|Zwei Wochen Licht}}","{{Do you wake up more easily? Look at your bedtimes too. Keep what was easy.|Kommst du leichter aus dem Bett? Schau auch auf deine Einschlafzeiten. Behalte, was leicht war.}}",day 14,,

    type,key,title,text,kind,days,time,sound,bell
    session,calm-start,"{{Three calm minutes|Drei ruhige Minuten}}","{{Standing or sitting, at the window or outside.|Im Stehen oder Sitzen, am Fenster oder draußen.}}",breathing,daily,wake+30,silence,end

    type,title,say,kind,duration,breath
    step,"{{Arrive|Ankommen}}","{{Good morning. [pause 1s] Feel your feet on the ground. [pause 3s] Let your shoulders drop. [pause 3s]|Guten Morgen. [pause 1s] Spür deine Füße auf dem Boden. [pause 3s] Lass die Schultern fallen. [pause 3s]}}",audio,,
    step,"{{Breathe|Atmen}}","{{Breathe in calmly, and out calmly.|Atme ruhig ein, und ruhig aus.}}",breathe,2m,5-0-5-0
    step,"{{Look ahead|Nach vorne schauen}}","{{What is the one thing that matters today? [pause 8s] Good. Begin with it.|Was ist heute die eine wichtige Sache? [pause 8s] Gut. Beginne damit.}}",audio,,

    type,key,title,metric,compare,value,per,count,if,then,text
    target,daylight,"{{Daylight|Tageslicht}}",daylight,>=,20m,day,5,,,
    rule,late-night,,,,,,,timeAsleep < 6h,note,"{{A short night. Light helps today more than a second coffee.|Eine kurze Nacht. Licht hilft heute mehr als ein zweiter Kaffee.}}"
    """

    // EFSA 2015: up to 400 mg a day and 200 mg at once are no concern for healthy adults. Juliano and Griffiths 2004: headaches when
    // stopping begin after 12 to 24 hours and last two to nine days, so this program goes down in steps.
    private static let caffeineTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,note
    program,caffeine-reset,"{{Caffeine reset|Koffein-Neustart}}","{{Three weeks: first earlier, then less, then find your own amount. In steps, so that your head doesn't complain.|Drei Wochen: zuerst früher, dann weniger, dann dein eigenes Maß finden. In Schritten, damit sich dein Kopf nicht beschwert.}}","{{Coffee for pleasure, not for getting through the day.|Kaffee zum Genießen, nicht zum Durchhalten.}}",Hera,21 days,monday,{{en|de}},"EFSA 2015, EFSA Journal 13(5); Juliano and Griffiths 2004, Psychopharmacology 176(1)"

    type,key,title,text,week
    phase,earlier,"{{Earlier|Früher}}","{{Drink as much as always, but only until noon.|Trink so viel wie immer, aber nur bis Mittag.}}",1
    phase,less,"{{Less|Weniger}}","{{One cup less every two days, or half decaf.|Alle zwei Tage eine Tasse weniger, oder zur Hälfte koffeinfrei.}}",2
    phase,yours,"{{Your amount|Dein Maß}}","{{One or two cups in the morning. Watch how you sleep.|Ein bis zwei Tassen am Vormittag. Beobachte, wie du schläfst.}}",3

    type,key,title,text,phase,days,time
    habit,no-coffee-after-noon,"{{No coffee after noon|Kein Kaffee nach Mittag}}","{{Cola, energy drinks, black and green tea count too.|Cola, Energydrinks, schwarzer und grüner Tee zählen auch.}}",,daily,noon
    habit,first-cup-later,"{{First cup after breakfast|Erste Tasse nach dem Frühstück}}","{{Water first.|Zuerst Wasser.}}",less,daily,morning
    habit,one-less,"{{One cup less than last week|Eine Tasse weniger als letzte Woche}}",,less,daily,
    habit,at-most-two,"{{At most two cups|Höchstens zwei Tassen}}",,yours,daily,
    card,why,"{{Why slowly?|Warum langsam?}}","{{If you stop from one day to the next, a headache and tiredness are common for a few days. That is harmless, but unpleasant. In small steps you hardly notice it.|Wenn du von heute auf morgen aufhörst, sind ein paar Tage Kopfweh und Müdigkeit üblich. Das ist harmlos, aber unangenehm. In kleinen Schritten merkst du kaum etwas.}}",,day 1,
    card,half-life,"{{How long coffee stays|Wie lange Kaffee bleibt}}","{{After five to six hours about half of the caffeine is still there. A coffee at four in the afternoon is half a coffee at ten in the evening.|Nach fünf bis sechs Stunden ist etwa die Hälfte des Koffeins noch da. Ein Kaffee um vier am Nachmittag ist ein halber Kaffee um zehn am Abend.}}",,day 4,
    card,how-much,"{{How much is all right?|Wie viel ist in Ordnung?}}","{{Up to 400 mg a day are no concern for healthy adults, that is about four small cups. In pregnancy it is 200 mg. Hera's caffeine page shows what is still active in the evening.|Bis 400 mg am Tag sind für gesunde Erwachsene unbedenklich, das sind etwa vier kleine Tassen. In der Schwangerschaft sind es 200 mg. Die Koffein-Seite in Hera zeigt, was am Abend noch wirkt.}}",,day 8,
    card,result,"{{Three weeks|Drei Wochen}}","{{Compare your nights of the first and the third week. Then decide which cup you really like, and keep that one.|Vergleich deine Nächte der ersten und der dritten Woche. Dann entscheide, welche Tasse du wirklich magst, und behalte sie.}}",,day 21,

    type,key,title,metric,compare,value,per,count,week,if,then,text
    target,limit,"{{Caffeine|Koffein}}",caffeine,<=,400,day,,1,,,
    target,lower-limit,"{{Caffeine|Koffein}}",caffeine,<=,200,day,5,3,,,
    rule,much-yesterday,,,,,,,,caffeine > 400,note,"{{Yesterday was a lot of coffee. Today a glass of water before every cup.|Gestern war viel Kaffee. Heute ein Glas Wasser vor jeder Tasse.}}"

    type,key,title,text,kind,unit,time,factor,metric,value,baseline_days,test_days
    factor,late-coffee,"{{Coffee after noon?|Kaffee nach Mittag?}}",,toggle,,day,,,,,
    experiment,coffee-and-sleep,"{{Do I sleep better without coffee after noon?|Schlafe ich ohne Kaffee nach Mittag besser?}}","{{For later, when the three weeks are over: a coin decides on which days.|Für später, wenn die drei Wochen vorbei sind: Eine Münze entscheidet, an welchen Tagen.}}",alternate,,,late-coffee,sleepScore,no,10,10
    """

    // Balban et al. 2023: five minutes a day for a month; breathing with a long out-breath (cyclic sighing) improved mood most.
    // About six breaths a minute is the usual rate of slow-breathing studies (Zaccaro et al. 2018).
    private static let stressTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,style,sound,note
    program,stress-down,"{{Stress down in 5 minutes a day|Weniger Stress in 5 Minuten am Tag}}","{{One breathing exercise a day, a new one every week. In the last week you take the one you like best.|Eine Atemübung am Tag, jede Woche eine neue. In der letzten Woche nimmst du die, die dir am besten gefällt.}}","{{A calmer body in a few breaths.|Mit wenigen Atemzügen ruhiger werden.}}",Hera,4 weeks,today,{{en|de}},calm,none,"Balban et al. 2023, Cell Rep Med 4(1); Zaccaro et al. 2018, Front Hum Neurosci 12"

    type,key,title,text,kind,week,days,time,bell
    session,long-out,"{{Long breath out|Lang ausatmen}}","{{The simplest one. It works on the bus as well.|Die einfachste. Sie geht auch im Bus.}}",breathing,1/4,daily,afternoon,end

    type,title,say,kind,duration,breath
    step,"{{Sit down|Hinsetzen}}","{{Sit down or stand still. Put your feet on the floor. [pause 3s] Breathe in for four, and out for six. If you get dizzy, breathe normally again.|Setz dich hin oder bleib stehen. Stell die Füße auf den Boden. [pause 3s] Atme vier Sekunden ein, und sechs aus. Wenn dir schwindlig wird, atme wieder normal.}}",audio,,
    step,"{{Breathe|Atmen}}",,breathe,4m 30s,4-0-6-0
    step,"{{Finish|Abschließen}}","{{Let your breath go by itself. [pause 6s] How do your shoulders feel now?|Lass den Atem wieder von selbst gehen. [pause 6s] Wie fühlen sich deine Schultern jetzt an?}}",audio,,

    type,key,title,text,kind,week,days,time,bell
    session,double-breath,"{{Double breath in|Zweimal ein, lang aus}}","{{Breathe in, take a little more on top, then a long breath out through the mouth.|Einatmen, noch ein bisschen dazu, dann lang durch den Mund aus.}}",breathing,2,daily,afternoon,end

    type,title,say,kind,duration,breath
    step,"{{Try it|Probieren}}","{{Breathe in through your nose. Take one more small breath on top. Then let everything flow out through your mouth, slowly.|Atme durch die Nase ein. Nimm noch einen kleinen Atemzug dazu. Dann lass alles langsam durch den Mund hinausströmen.}}",audio,,
    step,"{{Breathe|Atmen}}",,breathe,4m 30s,2+1-0-6-0
    step,"{{Finish|Abschließen}}","{{Breathe normally again. [pause 6s] Good.|Atme wieder normal. [pause 6s] Gut.}}",audio,,

    type,key,title,text,kind,week,days,time,bell
    session,even-breath,"{{Even breath|Gleichmäßig atmen}}","{{About six breaths a minute. A quiet, round rhythm.|Etwa sechs Atemzüge pro Minute. Ein ruhiger, runder Rhythmus.}}",breathing,3,daily,afternoon,end

    type,title,say,kind,duration,breath
    step,"{{Sit down|Hinsetzen}}","{{Lay a hand on your belly. [pause 3s] Feel how it rises when you breathe in, and sinks when you breathe out.|Leg eine Hand auf den Bauch. [pause 3s] Spür, wie er sich beim Einatmen hebt und beim Ausatmen senkt.}}",audio,,
    step,"{{Breathe|Atmen}}",,breathe,4m 30s,5-0-5-0
    step,"{{Finish|Abschließen}}","{{Stay for a moment. [pause 8s] Then go on, a little slower than before.|Bleib noch einen Moment. [pause 8s] Dann mach weiter, etwas langsamer als vorhin.}}",audio,,

    type,key,title,text,days,time
    habit,one-breath,"{{One long breath before you open the inbox|Ein langer Atemzug, bevor du die Mails öffnest}}",,weekdays,morning
    card,why-breath,"{{Why the breath?|Warum der Atem?}}","{{Your heart beats a little slower while you breathe out. A long breath out is the quickest way to talk to your nerves. It doesn't take the problem away, but you look at it more calmly.|Beim Ausatmen schlägt dein Herz ein bisschen langsamer. Lang ausatmen ist der schnellste Weg, mit deinen Nerven zu reden. Das Problem ist danach noch da, aber du schaust ruhiger darauf.}}",day 1,
    card,when,"{{When it is loud|Wenn es laut wird}}","{{Three breaths are enough before a difficult call. Nobody notices.|Drei Atemzüge vor einem schwierigen Telefonat reichen. Niemand merkt es.}}",day 9,
    card,choose,"{{Your exercise|Deine Übung}}","{{Which one was the most pleasant? Take that one from now on. If the pressure stays high for weeks, talk to someone about it, a friend or your doctor.|Welche war am angenehmsten? Nimm ab jetzt diese. Wenn der Druck wochenlang hoch bleibt, sprich mit jemandem darüber, mit einem Freund oder deiner Ärztin.}}",day 22,

    type,key,title,metric,compare,value,per,count,if,then,text
    target,mindful,"{{Calm minutes|Ruhige Minuten}}",mindfulMinutes,>=,4m,day,5,,,
    rule,full-day,,,,,,,stress > 66,add even-breath,"{{Yesterday was tense. Take one more short break today.|Gestern war angespannt. Nimm dir heute eine kleine Pause mehr.}}"

    type,key,title,kind,value,time
    factor,inner-pressure,"{{How much pressure did you feel?|Wie viel Druck hast du gespürt?}}",scale,1-5,day
    """

    // Two days a week for all large muscles: WHO guideline 2020. Eight to twelve repetitions with two or three left is the usual start
    // for beginners (ACSM position stand 2009).
    private static let logInGeorge = "Twice a week the whole body, with your own weight or with dumbbells. Log your sets in George, Hera counts them automatically.|Zweimal pro Woche der ganze Körper, mit dem eigenen Gewicht oder mit Hanteln. Trag deine Sätze in George ein, Hera zählt sie automatisch mit."
    /// For people without George, who holds the sets.
    private static let recordStrength = "Twice a week the whole body, with your own weight or with dumbbells. Record each session as strength training, Hera counts it.|Zweimal pro Woche der ganze Körper, mit dem eigenen Gewicht oder mit Hanteln. Zeichne jede Einheit als Krafttraining auf, Hera zählt sie mit."
    private static let strengthTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,style,link,note
    program,strength-basics,"{{Strength basics|Kraft-Grundlagen}}","{{\(logInGeorge)}}","{{Stronger legs, back and shoulders in eight weeks.|In acht Wochen kräftigere Beine, Rücken und Schultern.}}",Hera,8 weeks,monday,{{en|de}},motivational,george,"WHO guidelines on physical activity 2020; ACSM position stand 2009, Med Sci Sports Exerc 41(3)"

    type,key,title,text,week,kind
    phase,learn,"{{Learn the moves|Bewegungen lernen}}","{{Light, slow, clean. Stop when three more would be possible.|Leicht, langsam, sauber. Hör auf, wenn noch drei gehen würden.}}",1-3,
    phase,build,"{{Get stronger|Kräftiger werden}}","{{When all sets feel easy, take a little more weight or a harder version.|Wenn alle Sätze leicht sind, nimm etwas mehr Gewicht oder eine schwerere Variante.}}",4-8,
    week,,"{{Easy week|Leichte Woche}}","{{One round less. Muscles grow while they rest.|Eine Runde weniger. Muskeln wachsen in der Pause.}}",5,easy

    type,key,title,text,kind,intensity,phase,week,days,duration,link
    session,full-body,"{{Whole body|Ganzer Körper}}","{{Two rounds. Rest as long as you need.|Zwei Runden. Mach Pause, so lang du brauchst.}}",strength,moderate,,1-3/5,mon;thu,,george

    type,session,title,text,kind,duration,count,group,rounds
    step,full-body,"{{Warm up|Aufwärmen}}","{{Walk on the spot, circle your arms, five slow squats.|Am Stand gehen, Arme kreisen, fünf langsame Kniebeugen.}}",timer,4m,,,
    step,full-body,"{{Squats|Kniebeugen}}","{{Sit back as if on a chair. Heels stay down.|Nach hinten setzen wie auf einen Sessel. Die Fersen bleiben unten.}}",count,,10,a,2
    step,full-body,"{{Push-ups|Liegestütze}}","{{At the wall, at the table or on the floor.|An der Wand, am Tisch oder am Boden.}}",count,,8,a,
    step,full-body,"{{Hip bridge|Brücke}}","{{Lie on your back, lift your hips, hold for a moment.|Auf dem Rücken liegen, Hüfte heben, kurz halten.}}",count,,12,a,
    step,full-body,"{{Rowing|Rudern}}","{{With a dumbbell, a band or a full bag. Pull to the hip.|Mit einer Hantel, einem Band oder einer vollen Tasche. Zur Hüfte ziehen.}}",count,,10,a,
    step,full-body,"{{Plank|Unterarmstütz}}","{{Straight line. Knees down is fine.|Gerade Linie. Knie am Boden ist in Ordnung.}}",timer,20s,,a,
    step,full-body,"{{Rest|Pause}}",,rest,90s,,a,

    type,key,title,text,kind,intensity,phase,week,days,duration,link
    session,full-body,"{{Whole body, three rounds|Ganzer Körper, drei Runden}}","{{The last two repetitions of a set may be hard.|Die letzten zwei Wiederholungen eines Satzes dürfen schwer sein.}}",strength,moderate,build,,mon;thu,,george

    type,session,title,text,kind,duration,count,group,rounds
    step,full-body,"{{Warm up|Aufwärmen}}","{{Walk on the spot, circle your arms, five slow squats.|Am Stand gehen, Arme kreisen, fünf langsame Kniebeugen.}}",timer,4m,,,
    step,full-body,"{{Squats|Kniebeugen}}","{{With weight in front of your chest, if you like.|Mit Gewicht vor der Brust, wenn du magst.}}",count,,12,a,3
    step,full-body,"{{Push-ups|Liegestütze}}","{{A little lower than last month.|Etwas tiefer als im letzten Monat.}}",count,,10,a,
    step,full-body,"{{Lunges|Ausfallschritte}}","{{Alternate legs. Hold on to something if you wobble.|Beine abwechseln. Halt dich fest, wenn du wackelst.}}",count,,12,a,
    step,full-body,"{{Rowing|Rudern}}","{{Shoulder blades together at the end.|Am Ende die Schulterblätter zusammen.}}",count,,12,a,
    step,full-body,"{{Plank|Unterarmstütz}}",,timer,40s,,a,
    step,full-body,"{{Rest|Pause}}",,rest,90s,,a,

    type,key,title,text,kind,intensity,days,duration
    session,loosen-up,"{{Ten minutes of mobility|Zehn Minuten Beweglichkeit}}","{{Hips, back, shoulders. Slowly, without pain.|Hüfte, Rücken, Schultern. Langsam, ohne Schmerzen.}}",mobility,rest,on demand,10m

    type,key,title,text,days
    test,count-test,"{{Test: push-ups and plank|Test: Liegestütze und Stütz}}","{{How many clean push-ups, how many seconds in the plank? Write it down. In week 8 you do it again.|Wie viele saubere Liegestütze, wie viele Sekunden im Stütz? Schreib es auf. In Woche 8 machst du es noch einmal.}}",day 4/53
    card,first,"{{Clean before heavy|Sauber vor schwer}}","{{Sore muscles after the first days are normal. A sharp pain in a joint is not: stop, choose an easier version. With an injury, back trouble or high blood pressure ask your doctor or physiotherapist first.|Muskelkater nach den ersten Tagen ist normal. Ein stechender Schmerz im Gelenk nicht: Hör auf und nimm eine leichtere Variante. Bei Verletzungen, Rückenproblemen oder hohem Blutdruck frag zuerst Ärztin oder Physiotherapeutin.}}",day 1
    card,protein,"{{Muscles need material|Muskeln brauchen Material}}","{{Eat something with protein at every meal: yoghurt, eggs, beans, fish, tofu. More than usual isn't needed at the start.|Iss zu jeder Mahlzeit etwas mit Eiweiß: Joghurt, Eier, Bohnen, Fisch, Tofu. Mehr als sonst brauchst du am Anfang nicht.}}",day 9

    type,session,key,title,kind,options
    step,count-test,push-ups,"{{Push-ups without a break|Liegestütze ohne Pause}}",question,
    step,count-test,plank,"{{Seconds in the plank|Sekunden im Unterarmstütz}}",question,

    type,key,title,metric,compare,value,per,week,if,then,text
    target,strength-time-2,"{{Strength training|Krafttraining}}",strengthMinutes,>=,20m,week,1-3/5,,,
    target,strength-time-3,"{{Strength training|Krafttraining}}",strengthMinutes,>=,30m,week,4/6-8,,,
    rule,tired,,,,,,,recovery < 34,replace full-body with loosen-up,"{{Today move a little, and lift again when you are rested.|Heute nur ein bisschen bewegen, und wieder heben, wenn du erholt bist.}}"
    """

    // Paluch et al. 2022: the benefit of more steps levels off at about 6,000 to 8,000 a day from 60 years on, at 8,000 to 10,000 before.
    private static let moveTable = """
    # Hera file v1
    type,key,title,text,goal,author,length,start,language,note
    program,move-more,"{{Move more|Mehr bewegen}}","{{A little more every week, spread over the day. No sports clothes needed.|Jede Woche ein bisschen mehr, über den Tag verteilt. Ohne Sportgewand.}}","{{8,000 steps on most days.|8.000 Schritte an den meisten Tagen.}}",Hera,4 weeks,monday,{{en|de}},"Paluch et al. 2022, Lancet Public Health 7(3)"

    type,key,title,text,week,days,time,duration,optional
    habit,after-lunch,"{{Ten minutes after lunch|Zehn Minuten nach dem Mittagessen}}","{{Once around the block.|Einmal um den Block.}}",,daily,noon,10m,
    habit,stairs,"{{Take the stairs|Stiegen statt Lift}}",,2-4,daily,,,
    habit,stand-up,"{{Stand up every hour|Jede Stunde aufstehen}}","{{Fetch water, open a window, phone standing.|Wasser holen, Fenster öffnen, im Stehen telefonieren.}}",3-4,weekdays,,,
    card,how,"{{Steps add up|Schritte sammeln sich}}","{{Ten minutes of walking are about 1,000 steps. Three short walks are worth as much as a long one.|Zehn Minuten Gehen sind etwa 1.000 Schritte. Drei kurze Wege zählen so viel wie ein langer.}}",,day 1,,,
    card,enough,"{{How many are enough?|Wie viele reichen?}}","{{More is better up to about 8,000 to 10,000 a day, from 60 years on up to about 6,000 to 8,000. If you walk 3,000 today, 4,500 are already a big step. Change the target if it doesn't suit you.|Mehr ist besser bis etwa 8.000 bis 10.000 am Tag, ab 60 Jahren bis etwa 6.000 bis 8.000. Wenn du heute 3.000 gehst, sind 4.500 schon ein großer Schritt. Ändere das Ziel, wenn es nicht passt.}}",,day 3,,,
    card,rain,"{{Rain?|Regen?}}","{{Walk while you are on the phone, get off one stop earlier, take the long way in the shop.|Geh beim Telefonieren auf und ab, steig eine Station früher aus, nimm im Geschäft den langen Weg.}}",,day 12,,,

    type,key,title,text,kind,intensity,week,days,time,duration,optional
    session,weekend-walk,"{{A longer walk|Ein längerer Spaziergang}}","{{With someone you like.|Mit jemandem, den du magst.}}",walking,easy,,sat,,45m,
    session,evening-walk,"{{Evening round|Abendrunde}}","{{A quarter of an hour in the fresh air.|Eine Viertelstunde an der frischen Luft.}}",walking,easy,,on demand,evening,15m,

    type,key,title,metric,compare,value,per,count,week,if,then,text
    target,steps-1,"{{Steps|Schritte}}",steps,>=,5000,day,5,1,,,
    target,steps-2,"{{Steps|Schritte}}",steps,>=,6000,day,5,2,,,
    target,steps-3,"{{Steps|Schritte}}",steps,>=,7000,day,5,3,,,
    target,steps-4,"{{Steps|Schritte}}",steps,>=,8000,day,5,4,,,
    rule,quiet-day,,,,,,,,steps < 4000,add evening-walk,"{{Yesterday was a quiet day. A short round in the evening does you good.|Gestern war ein ruhiger Tag. Eine kleine Runde am Abend tut gut.}}"
    rule,tired,,,,,,,,recovery < 34,shorten weekend-walk by 50%,"{{Short is fine today.|Kurz reicht heute.}}"
    """
}
