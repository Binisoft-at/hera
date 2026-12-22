import HeraBase

/// Every source of the guide, once. All links come from Hera's research files; a link is added there first.
public extension GuideSource {
    private static func s(_ english: String, _ german: String, _ address: String) -> GuideSource {
        GuideSource(LocalText(english, german), address)
    }

    // MARK: Training

    static let maxHeartRate = s("Tanaka 2001: maximum heart rate by age", "Tanaka 2001: Maximalpuls nach Alter",
                                "https://pubmed.ncbi.nlm.nih.gov/11153730/")
    static let exerciseZones = s("American College of Sports Medicine: exercise and intensity",
                                 "American College of Sports Medicine: Training und Intensität",
                                 "https://pubmed.ncbi.nlm.nih.gov/21694556/")
    static let trainingImpulse = s("Polar white paper: training load from heart rate",
                                   "Polar White Paper: Trainingsbelastung aus dem Puls",
                                   "https://www.polar.com/img/static/whitepapers/pdf/polar-training-load-pro-white-paper.pdf")
    static let perceivedEffort = s("Haddad 2017: effort rating as a measure of training",
                                   "Haddad 2017: empfundene Anstrengung als Maß für Training",
                                   "https://www.frontiersin.org/journals/neuroscience/articles/10.3389/fnins.2017.00612/full")
    static let loadRatioLimits = s("Impellizzeri 2020: limits of comparing short and long training load",
                                   "Impellizzeri 2020: Grenzen des Vergleichs von kurzer und langer Trainingsbelastung",
                                   "https://www.researchgate.net/publication/341936245_AcuteChronic_Workload_Ratio_Conceptual_Issues_and_Fundamental_Pitfalls")
    static let weeklySets = s("Pelland: weekly sets, muscle and strength", "Pelland: Sätze pro Woche, Muskeln und Kraft",
                              "https://www.semanticscholar.org/paper/The-Resistance-Training-Dose-Response:-Exploring-of-Pelland-Remmert/09fe56f89e54a93dc0ab4260976825479282d973")
    static let closeToFailure = s("Training close to failure and recovery afterwards",
                                  "Training nahe am Muskelversagen und die Erholung danach",
                                  "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9908800/")
    static let walkingCadence = s("Walking cadence and intensity", "Schrittfrequenz und Intensität beim Gehen",
                                  "https://pmc.ncbi.nlm.nih.gov/articles/PMC7654058")
    static let stepsReview = s("Paluch 2022: daily steps in 15 studies", "Paluch 2022: Schritte pro Tag in 15 Studien",
                               "https://pmc.ncbi.nlm.nih.gov/articles/PMC9289978/")
    static let activityDose = s("Arem 2015: how much activity, and what goes along with it",
                                "Arem 2015: wie viel Bewegung und was damit einhergeht",
                                "https://pmc.ncbi.nlm.nih.gov/articles/PMC4451435/")
    static let strengthDose = s("Momma 2022: strength training and health", "Momma 2022: Krafttraining und Gesundheit",
                                "https://pmc.ncbi.nlm.nih.gov/articles/PMC9209691/table/T1")
    static let fitnessByAge = s("FRIEND registry: VO₂max by age and sex", "FRIEND-Register: VO₂max nach Alter und Geschlecht",
                                "https://pubmed.ncbi.nlm.nih.gov/26455884/")
    static let fitnessAndHealth = s("Mandsager 2018: fitness in 122,000 treadmill tests",
                                    "Mandsager 2018: Fitness in 122.000 Laufbandtests",
                                    "https://pmc.ncbi.nlm.nih.gov/articles/PMC6324439/")

    // MARK: Body signals, Recovery, Stress, Energy

    static let hrvWatch = s("O'Grady 2024: HRV from Apple Watch compared with a chest strap",
                            "O'Grady 2024: HRV der Apple Watch im Vergleich mit einem Brustgurt",
                            "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC11478500/")
    static let normalRange = s("Altini: your own normal range for HRV", "Altini: dein eigener Normalbereich bei der HRV",
                               "https://marcoaltini.substack.com/p/whats-your-normal-range-for-heart")
    static let stressAndHRV = s("Kim 2018: stress and heart rate variability", "Kim 2018: Stress und Herzratenvariabilität",
                                "https://pubmed.ncbi.nlm.nih.gov/29486547/")
    static let stressWearables = s("University of Haifa: stress ratings and wearables",
                                   "Universität Haifa: Stressangaben und Wearables",
                                   "https://cris.haifa.ac.il/en/publications/assessing-stress-level-scores-against-wearables-driven-physiologi/")
    static let restingRates = s("Quer 2020: resting heart rate of 92,000 people", "Quer 2020: Ruhepuls von 92.000 Menschen",
                                "https://pubmed.ncbi.nlm.nih.gov/32023264/")
    static let restingRateRisk = s("Zhang 2016: resting heart rate and health", "Zhang 2016: Ruhepuls und Gesundheit",
                                   "https://pmc.ncbi.nlm.nih.gov/articles/PMC4754196/")
    static let breathingNights = s("Miller 2020: breathing rate at night", "Miller 2020: Atemfrequenz in der Nacht",
                                   "https://journals.plos.org/plosone/article?id=10.1371%2Fjournal.pone.0243693")
    static let breathingInfection = s("Natarajan 2020: breathing rate and infections",
                                      "Natarajan 2020: Atemfrequenz und Infekte",
                                      "https://www.nature.com/articles/s41746-020-00363-7")
    static let skinTemperature = s("Smarr 2020: skin temperature from a wearable", "Smarr 2020: Hauttemperatur aus einem Wearable",
                                   "https://www.nature.com/articles/s41598-020-78355-6.pdf")
    static let earlySignals = s("Alavi 2022: early signals from a watch", "Alavi 2022: frühe Signale aus der Uhr",
                                "https://www.nature.com/articles/s41591-021-01593-2")
    static let oxygenWatch = s("Blood oxygen from Apple Watch: a review", "Blutsauerstoff mit der Apple Watch: eine Übersicht",
                               "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10039641/")
    static let howYouFeel = s("Saw 2016: how athletes feel says a lot", "Saw 2016: Wie sich Sportler fühlen, sagt viel aus",
                              "https://bjsm.bmj.com/content/50/5/281.short")
    static let sleepPressure = s("The two processes that control sleep", "Die zwei Vorgänge, die den Schlaf steuern",
                                 "https://pmc.ncbi.nlm.nih.gov/articles/PMC4780325/figure/F2")
    static let shortNights = s("Van Dongen 2003: several short nights add up",
                               "Van Dongen 2003: Mehrere kurze Nächte summieren sich",
                               "https://pubmed.ncbi.nlm.nih.gov/12683469/")
    static let shortBreaks = s("Albulescu 2022: short breaks at work", "Albulescu 2022: kurze Pausen bei der Arbeit",
                               "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9432722/")
    static let mentalWork = s("Wiehler 2022: tiredness after a day of demanding mental work",
                              "Wiehler 2022: Müdigkeit nach einem Tag mit fordernder Kopfarbeit",
                              "https://hal.sorbonne-universite.fr/hal-04534917")
    static let mindfulness = s("Mindfulness and heart rate variability: a review",
                               "Achtsamkeit und Herzratenvariabilität: eine Übersicht",
                               "https://pubmed.ncbi.nlm.nih.gov/33395216/")
    static let slowBreathing = s("Slow breathing: a review", "Langsames Atmen: eine Übersicht",
                                 "https://link.springer.com/article/10.1007/s12671-023-02294-2")
    static let scoresReview = s("Doherty 2025: 14 recovery and readiness scores compared",
                                "Doherty 2025: 14 Erholungswerte im Vergleich",
                                "https://doaj.org/article/e06b2cf2d8a0402d9af92b0a4c3cb1f9")

    // MARK: Sleep

    static let sleepStagesApple = s("Apple: how the watch estimates sleep stages (PDF)",
                                    "Apple: wie die Uhr Schlafphasen schätzt (PDF)",
                                    "https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf")
    static let sleepWatchTest = s("Schyvens 2025: six wearables in the sleep lab", "Schyvens 2025: sechs Wearables im Schlaflabor",
                                  "https://academic.oup.com/sleepadvances/article/6/2/zpaf021/8090472")
    static let sleepWearables = s("Robbins 2024: three wearables in the sleep lab", "Robbins 2024: drei Wearables im Schlaflabor",
                                  "https://pubmed.ncbi.nlm.nih.gov/39460013/")
    static let deepSleepAverages = s("Deep sleep of Apple Watch users", "Tiefschlaf von Menschen mit Apple Watch",
                                     "https://www.empirical.health/blog/apple-watch-deep-sleep-meaning/")
    static let sleepQuality = s("National Sleep Foundation: what makes a good night",
                                "National Sleep Foundation: was eine gute Nacht ausmacht",
                                "https://www.healio.com/news/primary-care/20170130/national-sleep-foundation-defines-what-makes-a-good-night-s-sleep")
    static let sleepByAge = s("Ohayon 2004: normal sleep from childhood to old age",
                              "Ohayon 2004: normaler Schlaf von der Kindheit bis ins Alter",
                              "https://pmc.ncbi.nlm.nih.gov/articles/PMC5841578/")
    static let sleepNorms = s("Boulos 2019: normal values from sleep labs", "Boulos 2019: Normalwerte aus Schlaflaboren",
                              "https://www.pubmed.gov/31006560/")
    static let personalSleepNeed = s("Kitamura 2016: estimating the personal need for sleep",
                                     "Kitamura 2016: den eigenen Schlafbedarf schätzen",
                                     "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5075948/")
    static let sleepDuration = s("Yin 2017: sleep duration and health", "Yin 2017: Schlafdauer und Gesundheit",
                                 "https://pmc.ncbi.nlm.nih.gov/articles/PMC5634263/")
    static let regularSleep = s("Windred 2024: regular sleep in 61,000 people",
                                "Windred 2024: regelmäßiger Schlaf bei 61.000 Menschen",
                                "https://academic.oup.com/sleep/article/47/1/zsad253/7280269")
    static let regularSleepRisk = s("Cribb 2023: sleep regularity and health", "Cribb 2023: regelmäßiger Schlaf und Gesundheit",
                                    "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10666928/")
    static let heartRateDip = s("Heart rate dip in sleep and health", "Puls-Absenkung im Schlaf und Gesundheit",
                                "https://www.researchgate.net/publication/5890595_Blunted_Heart_Rate_Dip_During_Sleep_and_All-Cause_Mortality")

    // MARK: Food and body

    static let healthyDiet = s("World Health Organization: healthy diet", "Weltgesundheitsorganisation: gesunde Ernährung",
                               "https://www.who.int/news-room/fact-sheets/detail/healthy-diet")
    static let fatsAndCarbs = s("World Health Organization 2023: fats and carbohydrates",
                                "Weltgesundheitsorganisation 2023: Fette und Kohlenhydrate",
                                "https://www.who.int/news/item/17-07-2023-who-updates-guidelines-on-fats-and-carbohydrates")
    static let referenceValues = s("European Food Safety Authority: reference values",
                                   "Europäische Behörde für Lebensmittelsicherheit: Referenzwerte",
                                   "https://www.efsa.europa.eu/en/topics/topic/drv")
    static let waterNeed = s("European Food Safety Authority: water", "Europäische Behörde für Lebensmittelsicherheit: Wasser",
                             "https://www.efsa.europa.eu/sv/press/news/nda100326")
    static let caffeineSafety = s("European Food Safety Authority: caffeine",
                                  "Europäische Behörde für Lebensmittelsicherheit: Koffein",
                                  "https://efsa.europa.eu/en/efsajournal/pub/4102")
    static let sodiumNeed = s("European Food Safety Authority: sodium", "Europäische Behörde für Lebensmittelsicherheit: Natrium",
                              "https://www.ncbi.nlm.nih.gov/pmc/articles/PMC7009309/")
    static let healthyEatingIndex = s("Healthy Eating Index 2020", "Healthy Eating Index 2020",
                                      "https://epi.grants.cancer.gov/hei/hei-2020-table1.html")
    static let alternativeEatingIndex = s("Alternative Healthy Eating Index", "Alternative Healthy Eating Index",
                                          "https://pmc.ncbi.nlm.nih.gov/articles/PMC3738221/")
    static let proteinAthletes = s("Sports nutrition society: protein and exercise",
                                   "Fachgesellschaft für Sporternährung: Eiweiß und Training",
                                   "https://pubmed.ncbi.nlm.nih.gov/28642676/")
    static let proteinStrength = s("Morton 2018: protein and strength training", "Morton 2018: Eiweiß und Krafttraining",
                                   "https://pmc.ncbi.nlm.nih.gov/articles/PMC5867436/")
    static let caffeineBody = s("How the body handles caffeine", "Wie der Körper Koffein verarbeitet",
                                "https://www.ncbi.nlm.nih.gov/books/NBK430790/")
    static let caffeineSleep = s("Gardiner 2023: caffeine and sleep in 24 trials", "Gardiner 2023: Koffein und Schlaf in 24 Versuchen",
                                 "https://www.pubmed.gov/36870101/")
    static let alcoholHealth = s("Zhao 2023: alcohol and health in 107 studies", "Zhao 2023: Alkohol und Gesundheit in 107 Studien",
                                 "https://pmc.ncbi.nlm.nih.gov/articles/PMC10066463/")
    static let alcoholNight = s("Pietilä 2018: alcohol and recovery in the first hours of sleep",
                                "Pietilä 2018: Alkohol und Erholung in den ersten Schlafstunden",
                                "https://www.pubmed.gov/29549064/")
    static let alcoholREM = s("Alcohol and REM sleep: a review", "Alkohol und REM-Schlaf: eine Übersicht",
                              "https://pubmed.ncbi.nlm.nih.gov/39631226/")
    static let glucoseHealthy = s("Glucose sensors in healthy people", "Glukosesensoren bei gesunden Menschen",
                                  "https://scholarlycommons.henryford.com/endocrinology_articles/66")
    static let glucoseFastingLimit = s("American Diabetes Association 2026: glucose limits", "American Diabetes Association 2026: Grenzen für Glukose",
                                       "https://pmc.ncbi.nlm.nih.gov/articles/PMC12690183")
    static let glucoseTargets = s("Time in range: international targets for people with diabetes",
                                  "Zeit im Zielbereich: internationale Ziele für Menschen mit Diabetes",
                                  "https://pmc.ncbi.nlm.nih.gov/articles/PMC6973648")
    static let bloodPressureTrials = s("Ettehad 2016: lower blood pressure in 123 trials",
                                       "Ettehad 2016: niedrigerer Blutdruck in 123 Studien",
                                       "https://pubmed.ncbi.nlm.nih.gov/26724178/")
    static let bloodPressureLevels = s("Brunström 2018: which blood pressure level matters",
                                       "Brunström 2018: Auf welche Blutdruckwerte es ankommt",
                                       "https://pubmed.ncbi.nlm.nih.gov/29131895/")
    static let labRanges = s("Normal values and reference ranges for laboratory tests, 2025", "Normalwerte und Referenzbereiche von Laborwerten, 2025",
                             "https://pmc.ncbi.nlm.nih.gov/articles/PMC12096374/")
    static let labReportHelp = s("MedlinePlus: understanding lab results", "MedlinePlus: Laborwerte verstehen",
                                 "https://medlineplus.gov/lab-tests/how-to-understand-your-lab-results/")
    static let bloodSampling = s("European recommendation for taking blood, 2018", "Europäische Empfehlung zur Blutabnahme, 2018",
                                 "https://doi.org/10.1515/cclm-2018-0602")
    static let bloodFatsWithoutFasting = s("Nordestgaard 2016: blood fats without fasting", "Nordestgaard 2016: Blutfette ohne Nüchternheit",
                                           "https://pmc.ncbi.nlm.nih.gov/articles/PMC4929379/")
    static let bloodPressureGuideline = s("European Society of Cardiology 2024: blood pressure guideline",
                                          "Europäische Gesellschaft für Kardiologie 2024: Leitlinie zum Blutdruck",
                                          "https://doi.org/10.1093/eurheartj/ehae178")
    static let bloodAge = s("Levine 2018: PhenoAge, an age from nine blood values",
                            "Levine 2018: PhenoAge, ein Alter aus neun Blutwerten",
                            "https://pmc.ncbi.nlm.nih.gov/articles/PMC5940111/")
    static let ageAndRisk = s("Gompertz law: how risk grows with age", "Gompertz-Gesetz: wie das Risiko mit dem Alter wächst",
                              "https://en.wikipedia.org/wiki/Gompertz%E2%80%93Makeham_law_of_mortality")

    // MARK: Apple

    private static func apple(_ english: String, _ german: String, _ type: String) -> GuideSource {
        s("Apple: " + english, "Apple: " + german, "https://developer.apple.com/documentation/healthkit/" + type)
    }

    static let appleTypes = apple("all health data types", "alle Arten von Gesundheitsdaten", "hkquantitytypeidentifier")
    static let appleHeartRate = apple("heart rate", "Herzfrequenz", "hkquantitytypeidentifier/heartrate")
    static let appleRestingRate = apple("resting heart rate", "Ruheherzfrequenz", "hkquantitytypeidentifier/restingheartrate")
    static let appleEffort = apple("physical effort", "körperliche Anstrengung", "hkquantitytypeidentifier/physicaleffort")
    static let appleRecoveryMinute = apple("heart rate recovery", "Herzfrequenzerholung",
                                           "hkquantitytypeidentifier/heartraterecoveryoneminute")
    static let appleVO2Max = apple("VO₂max", "VO₂max", "hkquantitytypeidentifier/vo2max")
    static let appleWristTemperature = apple("wrist temperature in sleep", "Handgelenktemperatur im Schlaf",
                                             "hkquantitytypeidentifier/applesleepingwristtemperature")
    static let appleWorkoutEffort = apple("workout effort", "Trainingsanstrengung", "hkquantitytypeidentifier/workouteffortscore")
    static let appleNoise = apple("environmental sound", "Umgebungsgeräusche", "hkquantitytypeidentifier/environmentalaudioexposure")
    static let appleSteadiness = apple("walking steadiness", "Gangstabilität", "hkquantitytypeidentifier/applewalkingsteadiness")
    static let appleSleepStages = apple("sleep stages in Apple Health", "Schlafphasen in Apple Health", "hkcategoryvaluesleepanalysis")
    static let appleMood = apple("state of mind", "Gemütszustand", "hkstateofmind")
    static let appleHealthPrivacy = apple("how apps must protect health data", "wie Apps Gesundheitsdaten schützen müssen",
                                          "protecting-user-privacy")
    static let appleHealthAccess = apple("how access to health data works", "wie der Zugriff auf Gesundheitsdaten funktioniert",
                                         "authorizing-access-to-health-data")
    static let appleReviewRules = s("Apple: App Store rules for health apps", "Apple: App-Store-Regeln für Gesundheits-Apps",
                                    "https://developer.apple.com/app-store/review/guidelines/")
    static let appleOxygen = s("Apple: blood oxygen on Apple Watch", "Apple: Blutsauerstoff auf der Apple Watch",
                               "https://support.apple.com/en-al/120358")
    static let appleSleepScore = s("Apple: about the sleep score", "Apple: über den Schlafwert", "https://support.apple.com/guide/watch/view-your-sleep-score-apded441a669/watchos")
    static let appleTrainingLoad = s("Apple: training load on the watch", "Apple: Trainingsbelastung auf der Uhr",
                                     "https://www.apple.com/newsroom/2024/09/watchos-11-is-available-today/")

    // MARK: Other apps

    static let whoopStrain = s("WHOOP: how Strain works", "WHOOP: wie Strain funktioniert",
                               "https://www.whoop.com/us/en/thelocker/how-does-whoop-strain-work-101/")
    static let whoopRecovery = s("WHOOP: how Recovery works", "WHOOP: wie Recovery funktioniert",
                                 "https://whoop.com/thelocker/how-does-whoop-recovery-work-101")
    static let whoopSleep = s("WHOOP: sleep", "WHOOP: Schlaf", "https://support.whoop.com/s/article/WHOOP-Sleep?language=en_US")
    static let whoopStress = s("WHOOP: Stress Monitor", "WHOOP: Stress Monitor",
                               "https://www.whoop.com/ca/en/thelocker/introducing-stress-monitor-a-new-way-to-monitor-manage-stress/")
    static let whoopAge = s("WHOOP: Healthspan and WHOOP Age", "WHOOP: Healthspan und WHOOP Age",
                            "https://www.whoop.com/us/en/thelocker/healthspan/")
    static let ouraSleep = s("Oura: Sleep Score", "Oura: Schlafwert", "https://support.ouraring.com/hc/en-us/articles/360025445574")
    static let ouraReadiness = s("Oura: what goes into Readiness", "Oura: was in Readiness steckt",
                                 "https://support.ouraring.com/hc/lv/articles/360025589793")
    static let bevelStrain = s("Bevel: Strain Score", "Bevel: Strain Score", "https://help.bevel.health/en/articles/11257857")
    static let bevelRecovery = s("Bevel: Recovery Score", "Bevel: Recovery Score", "https://help.bevel.health/en/articles/11258177")
    static let bevelSleep = s("Bevel: Sleep Score", "Bevel: Sleep Score", "https://help.bevel.health/en/articles/11258625")
    static let bevelSleepBank = s("Bevel: Sleep Bank", "Bevel: Sleep Bank", "https://help.bevel.health/en/articles/11251073")
    static let bevelStress = s("Bevel: Stress Score", "Bevel: Stress Score", "https://help.bevel.health/en/articles/10580993")
    static let bevelEnergy = s("Bevel: Energy Bank", "Bevel: Energy Bank", "https://help.bevel.health/en/articles/11258369")
    static let bevelNutrition = s("Bevel: Nutrition Score", "Bevel: Nutrition Score", "https://help.bevel.health/en/articles/11248065")
    static let bevelLoad = s("Bevel: Cardio Load", "Bevel: Cardio Load", "https://www.bevel.health/blog/the-basics-cardio-load")
    static let garminEnergy = s("Garmin: Body Battery", "Garmin: Body Battery", "https://www.garmin.com/en-SG/blog/body-battery/")
}
