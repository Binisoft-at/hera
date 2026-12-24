import Foundation

/// The worked example at the end of the full prompt. Another AI copies what it sees, so this file is the most important part of the prompt;
/// a test makes sure it imports without a single problem.
enum HeraFileExample {
    static func full(german: Bool) -> String { TwoLanguages.resolve(base, german: german) }

    private static let base = """
    # Hera file v1
    type,key,title,text,goal,length,start,language,style,sound
    program,base-and-sleep,"{{Base and sleep, 8 weeks|Grundlage und Schlaf, 8 Wochen}}","{{Three easy rides a week, one steady evening routine. Bad nights make the day easier.|Drei lockere Ausfahrten pro Woche, eine feste Abendroutine. Nach schlechten Nächten wird der Tag leichter.}}","{{More endurance and a steady bedtime.|Mehr Ausdauer und eine feste Schlafenszeit.}}",8 weeks,monday,{{en|de}},calm,none

    type,key,title,text,week,kind
    phase,settle,"{{Settle in|Reinkommen}}","{{Short and easy. Regular matters more than long.|Kurz und locker. Regelmäßig ist wichtiger als lang.}}",1-3,
    phase,build,"{{Build|Aufbauen}}","{{A little longer each week.|Jede Woche ein bisschen länger.}}",4-7,
    phase,look,"{{Look back|Zurückschauen}}",,8,
    week,,"{{Easy week|Leichte Woche}}","{{Rest is part of the plan.|Erholung gehört zum Plan.}}",4,easy

    type,key,title,text,kind,intensity,phase,week,days,time,duration,bell
    session,easy-ride,"{{Easy ride|Lockere Ausfahrt}}","{{You can talk in whole sentences.|Du kannst in ganzen Sätzen reden.}}",cycling,zone2,settle,,mon;wed;sat,18:00,40m,
    session,easy-ride,"{{Easy ride|Lockere Ausfahrt}}","{{You can talk in whole sentences.|Du kannst in ganzen Sätzen reden.}}",cycling,zone2,build,,mon;sat,18:00,55m,
    session,easy-ride,"{{Easy ride|Lockere Ausfahrt}}","{{Shorter today. Enjoy it.|Heute kürzer. Genieß es.}}",cycling,zone2,,4/8,mon;sat,18:00,35m,
    session,hills,"{{Three hills|Drei Anstiege}}","{{Hard, but even: the third hill as fast as the first.|Hart, aber gleichmäßig: der dritte Anstieg so schnell wie der erste.}}",cycling,hard,build,5-7,wed,18:00,,start;end
    session,stretch,"{{Ten easy minutes|Zehn ruhige Minuten}}","{{Loosen hips and back.|Hüfte und Rücken lockern.}}",stretching,rest,,,on demand,,10m,

    type,session,key,title,text,kind,duration,group,rounds,intensity,options
    step,hills,,"{{Warm up|Aufwärmen}}","{{Easy, last minute a little faster.|Locker, die letzte Minute etwas schneller.}}",timer,12m,,,zone2,
    step,hills,,"{{Uphill|Bergauf}}",,timer,4m,a,3,zone4,
    step,hills,,"{{Roll|Ausrollen}}",,rest,3m,a,,zone1,
    step,hills,,"{{Cool down|Auslaufen}}",,timer,8m,,,zone1,
    step,hills,effort,"{{How hard was it?|Wie anstrengend war es?}}",,question,,,,,"{{easy; good; too much|leicht; passend; zu viel}}"

    type,key,title,text,say,kind,days,time,sound,bell,style
    session,wind-down,"{{Fall asleep calmly|Ruhig einschlafen}}","{{Lie down, lamp off, phone away.|Hinlegen, Licht aus, Handy weg.}}","{{Good evening. [pause 2s] The day is done. Nothing more has to happen now. [pause 4s]|Guten Abend. [pause 2s] Der Tag ist vorbei. Jetzt muss nichts mehr passieren. [pause 4s]}}",audio,daily,bed-20,rain,end,meditative

    type,title,say,kind,duration,breath,style
    step,"{{Breathe slowly|Langsam atmen}}","{{Breathe in through your nose, and longer out.|Atme durch die Nase ein, und länger aus.}}",breathe,3m,4-0-6-0,
    step,"{{Relax|Loslassen}}","{{Let your shoulders sink. [pause 5s] Soften your jaw. [pause 5s] Feel how heavy your legs are. [pause 8s] If a thought comes, let it pass. [pause 10s] Good night.|Lass die Schultern sinken. [pause 5s] Lockere den Kiefer. [pause 5s] Spür, wie schwer deine Beine sind. [pause 8s] Wenn ein Gedanke kommt, lass ihn ziehen. [pause 10s] Gute Nacht.}}",audio,,,sleepy

    type,key,title,text,days,time,count,amount,optional
    habit,morning-light,"{{Ten minutes outside|Zehn Minuten hinaus}}","{{Without sunglasses. Clouds are fine.|Ohne Sonnenbrille. Wolken machen nichts.}}",daily,wake+20,,,
    habit,water,"{{A glass of water|Ein Glas Wasser}}",,daily,,6,,yes
    supplement,magnesium,Magnesium,"{{You told me you take it.|Du hast gesagt, dass du es nimmst.}}",daily,evening,,"{{as on your package|wie auf deiner Packung}}",yes
    reminder,screens-off,"{{Screens off|Bildschirme aus}}","{{One hour until bed.|Noch eine Stunde bis zum Schlafengehen.}}",daily,bed-60,,,
    card,why-easy,"{{Why easy?|Warum locker?}}","{{Easy rides build the base that hard ones stand on. If you can sing, ride faster. If you can't talk, ride slower.|Lockere Ausfahrten bauen die Grundlage, auf der die harten stehen. Wenn du singen kannst, fahr schneller. Wenn du nicht reden kannst, fahr langsamer.}}",day 1,,,,
    card,halfway,"{{Halfway|Halbzeit}}","{{Look at your sleep of the last four weeks. What helped?|Schau dir deinen Schlaf der letzten vier Wochen an. Was hat geholfen?}}",day 29,,,,

    type,key,title,metric,compare,value,per,count,week,date,from
    target,sleep-time,"{{Enough sleep|Genug Schlaf}}",timeAsleep,>=,7h 15m,day,5,,,
    target,bedtime,"{{Asleep in time|Rechtzeitig schlafen}}",bedtime,<=,23:15,day,5,,,
    target,endurance,"{{Easy minutes|Lockere Minuten}}",zones23Minutes,>=,2h,week,,1-3,,
    target,endurance-more,"{{Easy minutes|Lockere Minuten}}",zones23Minutes,>=,1h 45m,week,,5-7,,
    test,fitness,"{{Fitness value|Fitnesswert}}",vo2Max,>=,40,,,8,,
    goal,resting-heart-rate,"{{Calmer heart|Ruhigeres Herz}}",restingHeartRate,<=,56,,,,2027-06-01,61

    type,key,if,then,text
    rule,tired,recovery < 34,replace hills with easy-ride; shorten easy-ride by 50%,"{{Your body asks for an easy day.|Dein Körper will heute einen leichten Tag.}}"
    rule,short-night,timeAsleep < 6h,move hills to tomorrow,"{{Hard rides wait for a better night.|Harte Einheiten warten auf eine bessere Nacht.}}"
    rule,debt,sleepBank < -5 and hrv avg7 < 45,shift wind-down by -30m; note,"{{Go to bed half an hour earlier today.|Geh heute eine halbe Stunde früher ins Bett.}}"
    rule,away,mode = travel,replace workouts with stretch,"{{On the road ten minutes are enough.|Unterwegs reichen zehn Minuten.}}"

    type,key,title,text,kind,time,factor,metric,value,baseline_days,test_days
    factor,late-screen,"{{Phone in bed?|Handy im Bett?}}",,toggle,night,,,,,
    experiment,no-phone,"{{Do I sleep better without my phone in bed?|Schlafe ich ohne Handy im Bett besser?}}","{{Two weeks as usual, two weeks without.|Zwei Wochen wie gewohnt, zwei Wochen ohne.}}",before_after,,late-screen,sleepScore,no,14,14
    """
}
