import HeraBase

/// Every constant behind Recovery, Stress, Energy, the usual ranges and the alerts, in one place, so the
/// "How Hera calculates this" pages can show them.
///
/// "Own choice" means: no source gives this number, the reason stands next to it. The sources were read as summaries.
public enum ReadinessConstants {
    /// The personal baseline that everything else is compared with.
    public enum Baseline {
        /// Days before the day itself. Altini, Bevel and Athlytic all compare with about 60 days.
        public static let windowDays = 60
        /// Makes the median absolute deviation comparable to a standard deviation for normally spread data (Leys 2013).
        public static let madFactor = 1.4826
        /// The prior spread counts like this many nights. Own choice: own data gets half the weight after two weeks.
        public static let priorNights = 14.0
        /// Below this there is no comparison at all. Own choice: a median of two values says nothing.
        public static let minimumNights = 3
        /// Below this a score is marked "calibrating": the prior still weighs more than the person's own data.
        public static let matureNights = 14
        /// The week around last night, and the fewest values it needs (Plews: at least 3 valid HRV days a week).
        public static let weekDays = 7
        public static let weekMinimum = 3
        /// Unit of the weekly deviation: 0.5 SD, the smallest worthwhile change (Javaloyes, TrainingPeaks).
        public static let weekUnit = 0.5
        /// Last night leads because the score is about today; the week damps noise. Own choice.
        public static let nightShare = 0.6
        public static let weekShare = 0.4
    }

    /// Typical spread from night to night, used until the person's own spread is known.
    public enum PriorSD {
        /// ln units. Dense readings (up to every 5 minutes). Own choice, near the 9.5 % seen in runners (Nuuttila 2024).
        public static let denseHRV = 0.15
        /// ln units. About four readings a night: √(0.15² + 0.30² / 4).
        public static let sparseHRV = 0.21
        /// bpm. Runners vary by 1.3–1.8 bpm at 55 (Nuuttila); raised because daily life has alcohol, late meals and travel.
        public static let sleepingHeartRate = 2.5
        /// Breaths per minute. 0.51 ± 0.20 within a person over 30 nights (Miller 2020).
        public static let respiratoryRate = 0.5
        /// °C. Own choice: no published number for Apple's wrist temperature.
        public static let wristTemperature = 0.20
        /// Percent. Own choice.
        public static let oxygen = 1.0
        /// Minutes. Own choice.
        public static let timeAsleep = 60.0
        /// Minutes. Own choice: a watch only estimates the stages, so they swing by more than the body does.
        public static let deepSleep = 15.0
        public static let remSleep = 20.0
        /// Minutes. Own choice.
        public static let sleepLatency = 8.0
        /// Minutes, for falling asleep and waking up. Own choice: weekends are often an hour later.
        public static let sleepTimes = 45.0
        /// bpm, for daytime and walking heart rate. Own choice: days differ more than nights do.
        public static let daytimeHeartRate = 4.0

        public static func hrv(_ kind: HRVKind) -> Double { kind == .nativeRMSSD ? denseHRV : sparseHRV }
    }

    /// What counts as a reading. Wider than any healthy adult, narrow enough to drop sensor errors. Own choice.
    public enum Plausible {
        /// The same limits as in Strain, so a wrong reading can't drop out there and turn into stress here.
        public static let heartRate = 30.0...230.0
        public static let hrv = 2.0...400.0
        public static let respiratoryRate = 4.0...50.0
        public static let oxygen = 60.0...100.0
        public static let wristTemperature = 25.0...43.0
    }

    public enum Night {
        /// Heart rate is averaged in 5-minute pieces first, so a minute with many readings doesn't weigh more.
        public static let pieceMinutes = 5
        /// About 1 h 40 of data. Older watches measure only every 5 minutes or so at night. Own choice.
        public static let minimumPieces = 20
        /// Single oxygen readings contain outliers. Own choice.
        public static let minimumOxygenReadings = 3
        /// Spread inside a night (ln units) when there are fewer than three HRV readings. Own choice.
        public static let hrvSpreadInNight = 0.30
    }

    /// Heart rate variability from single heartbeats.
    public enum Beats {
        /// Milliseconds between two beats: 30–200 bpm. Own choice.
        public static let interval = 300.0...2_000.0
        /// Two neighbouring intervals may differ by 20 % at most (Malik's rule, PMC6158074).
        public static let maximumStep = 0.20
        /// Own choice: fewer differences give a number that is mostly chance.
        public static let minimumDifferences = 20
        /// Recordings with more than 25 % unusable beats are dropped (quoted in Svane 2023).
        public static let minimumShare = 0.75
    }

    public enum Recovery {
        /// A completely normal day. Medium, just below the high band. Own choice.
        public static let normal = 60.0
        /// Steepness: one unit worse gives 31, one unit better 83. Own choice.
        public static let slope = 1.2
        public static let floor = 1.0
        public static let ceiling = 99.0

        /// HRV and heart rate are the most used inputs of such scores (Doherty 2025) and WHOOP calls HRV the most
        /// important one. The numbers are an own choice; equal weights would change the score by 1.2 points on average.
        public static let hrvWeight = 0.35
        public static let heartRateWeight = 0.25
        public static let sleepWeight = 0.25
        /// Self-reports follow training load at least as well as measurements (Saw 2016), but they are optional.
        public static let checkInWeight = 0.15

        public static let worst = -3.0
        public static let best = 2.0
        /// More HRV isn't always better: overreached athletes can show very high values. The value is an own choice.
        public static let bestHRV = 1.5
        /// Low HRV with a clearly low heart rate is common in trained people (Plews), so it counts half. Own choice.
        public static let saturationHeartRate = 1.0
        public static let saturationShare = 0.5
        /// Few HRV readings make HRV count less, but never less than this. Own choice.
        public static let minimumQuality = 0.2

        /// A normal night until the person has nights of their own, and never less than this: ordinary good nights land near
        /// 80–88, and somebody who always sleeps too little must not have short nights called normal (spec 04, section 4.1).
        public static let sleepCenter = 80.0
        /// Smallest unit of the Sleep score. Simulated ordinary nights vary by 6–9 points.
        public static let sleepSpread = 8.5

        /// The middle of the 1–5 scale counts like seven earlier answers. Own choice.
        public static let checkInCenter = 3.0
        public static let checkInPrior = 7.0
        public static let checkInSpread = 0.7

        /// Apple also asks for seven nights before it shows typical ranges (support.apple.com/120142).
        public static let guardNights = 7
        /// Breathing rate and temperature count only when they rise clearly; both rise in illness (Natarajan 2020,
        /// Smarr 2020). Slopes and caps are an own choice.
        public static let guardStart = 1.5
        public static let guardSlope = 0.50
        public static let guardSpan = 2.0
        /// Most people are at 95–100 % and lower values asleep are expected (support.apple.com/120358).
        public static let oxygenLimit = 94.0
        public static let oxygenStart = 2.0
        public static let oxygenSlope = 0.25
        /// All guards together never take more than this. Own choice.
        public static let guardLimit = 1.5

        /// Uncertainty of each part for the likely range (in the units of the parts). Own choice; 0.45 is about
        /// four points of the Sleep score.
        public static let heartRateError = 0.3
        public static let sleepError = 0.45
        public static let checkInError = 0.5

        /// Close to the "about 30 days" Bevel names.
        public static let fullConfidenceNights = 28.0
        public static let highConfidence = 0.70
        public static let mediumConfidence = 0.40
        /// Late night data still changes the score until noon; then it is frozen. Own choice.
        public static let freezeMinute = 12 * 60
    }

    public enum Stress {
        public static let binMinutes = 15
        /// More than half of the 15 minutes asleep, or more than half of them counted for Strain. Own choice.
        public static let majorityMinutes = 8
        /// Bevel resumes about 12 minutes after a workout; one bin is 15.
        public static let cooldownMinutes = 15.0
        /// Without a mark from the watch a reading needs this many minutes without a step before it: Apple's own "sedentary"
        /// also means still for five minutes.
        public static let stillMinutes = 5
        /// HRV readings up to this far from the middle of a bin count for it.
        public static let hrvReachMinutes = 15.0
        /// About two hours. Fewer bins don't describe a day or a night. Own choice.
        public static let minimumBins = 8
        /// Fewest bins with HRV before a day tells something about usual HRV awake.
        public static let minimumHRVBins = 3
        public static let minimumReferenceDays = 3
        /// Spread of heart rate and HRV while awake and still. Own choice: no source found.
        public static let heartRateSD = 8.0
        public static let hrvSD = 0.35
        /// Heart rate leads: it followed self-reported stress best in a lab study (Haifa). The split is an own choice.
        public static let heartRateShare = 0.6
        public static let hrvShare = 0.4
        public static let lowest = -3.0
        public static let highest = 4.0
        /// Sitting quietly at the usual heart rate. Garmin's "rest" range also ends at 25.
        public static let quiet = 25.0
        /// One unit more arousal triples the odds: 25 → 50 → 75 → 90. Own choice.
        public static let base = 3.0
        /// Less than this share of the awake, quiet time measured → "partly measured".
        public static let minimumCoverage = 0.5
        /// Window before and after a mindful session for its effect.
        public static let mindfulCompareMinutes = 30.0
    }

    public enum Energy {
        public static let stepHours = 0.25
        /// Time constants of the two-process model of sleep (PMC4780325): how fast sleep pressure builds and falls.
        public static let awakeHours = 18.2
        public static let asleepHours = 4.2
        /// Each hour of sleep debt lowers what a night can refill. Concept from Van Dongen's group; the size is an own choice.
        public static let debtPerHour = 2.5
        public static let maximumDebtHours = 8.0
        /// Lapses grow with wakefulness beyond this (Van Dongen 2003). The factor is an own choice.
        public static let longAwakeHours = 15.84
        public static let longAwakeFactor = 1.5
        /// A restless night refills less (Garmin describes this for illness): stress 5 → full speed, 37 → a fifth. Own choice.
        public static let chargeZero = 45.0
        public static let chargeSpan = 40.0
        public static let minimumCharge = 0.2
        public static let chargeWithoutStress = 0.8
        /// Quiet rest halves the drain at most: only sleep refills. Own choice.
        public static let restShare = 0.5
        /// Per hour at stress 75. Own choice: about doubles the drain of being awake.
        public static let stressPerHour = 0.06
        public static let stressSpan = 50.0
        public static let maximumStressFactor = 1.5
        /// Per point of Strain. Own choice: Strain 75 costs 45 % of what is left, 30 costs 21 %.
        public static let perStrain = 0.008
        /// Per focus unit of 50 minutes. Small on purpose: part of it already shows as measured stress (Wiehler 2022).
        public static let perFocusUnit = 0.02
        public static let focusUnitMinutes = 50.0
        public static let maximumFocusUnits = 8.0
        /// Short breaks raise vigour slightly (Albulescu 2022). Size and cap are an own choice.
        public static let perMindfulMinute = 0.1
        public static let maximumMindful = 3.0
        /// Where a simulation starts when nothing is known. Any start is forgotten after three to four days.
        public static let unknownStart = 50.0
        public static let warmUpDays = 3
        public static let minimumMeasured = 0.5
        /// Quarter hours of sleep in one go that make a night: two hours, like the shortest main sleep in spec 05.
        public static let nightBins = 8
        /// Without a recorded night the day counts as really sleepless only when this share of it was measured. Own choice:
        /// a watch that charges at night leaves a gap, and the gap is not a night without sleep. A nap doesn't fill it.
        public static let sleeplessMeasured = 0.8
    }

    public enum UsualRange {
        /// Half width in personal SDs: 87 % of normal days are inside. Own choice, informative without an odd word every morning.
        public static let width = 1.5
        public static let minimumDays = 7
        /// Change of the weekly mean, in SDs, that counts as a trend: the smallest worthwhile change.
        public static let trend = 0.5
    }

    /// Where a value is heading that is measured now and then, such as weight. All numbers are an own choice.
    public enum SlowTrend {
        /// Days of readings that are looked at.
        public static let windowDays = 90
        /// The newest readings, or all of the last seven days when there are more.
        public static let recentReadings = 3
        public static let earlierReadings = 4
        /// Three readings scatter more than a whole week, so they have to move twice as far as `UsualRange.trend`.
        public static let change = 1.0
        /// The smallest change that counts, as a share of the chart's smallest height: 0.5 kg, about 0.7 for VO₂max.
        public static let smallestShare = 1.0 / 6
        /// An older last value says nothing about where it is heading now.
        public static let freshDays = 30
    }

    /// "Your body is busy with something."
    public enum BodyAlert {
        public static let minimumNights = 14
        public static let start = 1.0
        public static let span = 3.0
        public static let hrvShare = 0.5
        /// Smallest changes that count at all, so a very regular sleeper isn't alerted by tiny shifts. Own choice.
        public static let heartRateRise = 2.0
        public static let respiratoryRise = 0.6
        public static let temperatureRise = 0.2
        /// ln units: −10 %.
        public static let hrvDrop = 0.105
        /// Two signals or more, like Apple's Vitals. The levels come from a simulation of 20 years.
        public static let notice = 2.0
        public static let alert = 2.5
        public static let strong = 4.5
        public static let minimumSignals = 2
        /// An explanation such as alcohol counts for two nights, not for a third one in a row.
        public static let contextNights = 3
        public static let calm = 1.0
        public static let calmNights = 2
        public static let daysBetweenPushes = 7
        /// Without a restless night for this long an open episode ends. Own choice.
        public static let forgottenDays = 14
        /// Heart rate and HRV can swing for weeks after an illness (Natarajan 2020), so good values aren't celebrated.
        public static let settlingDays = 14
        /// Strain from this value on explains a restless body the next night.
        public static let hardStrain = 80.0
    }

    /// "Fatigue is building up."
    public enum Fatigue {
        public static let days = 3
        public static let minimumNights = 14
        /// Weekly mean against the usual value, in SDs: the smallest worthwhile change.
        public static let shift = 0.5
        /// Cardio load ratio of the load engine. Own choice.
        public static let loadRatio = 1.3
        /// Mean of the last check-ins. Own choice.
        public static let checkIn = 2.3
        public static let minimumCheckIns = 2
        public static let daysBetweenCards = 14
    }

    /// Bands of Recovery, Stress and Energy: 0–33, 34–66, 67–100, WHOOP's split. One rule to learn.
    public enum Bands {
        public static let medium = 34
        public static let high = 67
    }
}
