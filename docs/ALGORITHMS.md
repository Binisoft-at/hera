# How Hera calculates

Made from the texts inside the app (HeraGuide), so both always say the same. German in the app, English here.

Hera's scores are estimates made with care from published research. They are not clinically validated and no medical device. No maker of such scores has published a full validation yet.

## Strain

*How much did your heart and muscles work today?*

1. **Your range** Hera takes the range between your resting and your maximum heart rate. The maximum comes from your age and your hardest workouts, or from a test you enter.
2. **Every minute** Each minute with a raised pulse and movement gets points. Below 15% of your range there are none, and hard minutes get many more than easy ones.
3. **Every hard set** A hard set in the gym brings 4 points, multiplied by effort and muscle size. Warm-up sets count a quarter.
4. **From points to percent** All points of the day are added up. 100 points are 63%, 200 points are 86%. You come ever closer to 100% but never beyond.
5. **The likely range** Pulse and maximum are never exact. Next to the number you therefore see a range.

| Part | Weight | How it counts |
|---|---|---|
| Heart | – | Points from every minute with a raised pulse and movement, in a workout or not. |
| Muscles | – | Points from your hard sets in George. Without sets Hera estimates from length and effort. |

Not included, and why:

- **A racing pulse at the desk** Coffee, heat or a tense meeting belong to Stress. No minute counts in both.
- **The kilos you lift** 100 kg are light for one person and heavy for another. That's why effort counts and not weight.
- **Your Recovery** It changes the target for the day, not the Strain itself.

Example: 30 minutes of brisk walking give about 12%, an easy 45-minute run about 48%, an hour of hard running about 64%, an hour in the gym about 63%.

Engine: `strain.v1`

Sources:

- [Polar white paper: training load from heart rate](https://www.polar.com/img/static/whitepapers/pdf/polar-training-load-pro-white-paper.pdf)
- [Tanaka 2001: maximum heart rate by age](https://pubmed.ncbi.nlm.nih.gov/11153730/)
- [Training close to failure and recovery afterwards](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9908800/)

## Recovery

*How does last night compare with your own normal?*

1. **Learn your normal** For each signal Hera takes the middle of your last 60 days and how much it usually varies.
2. **Compare the night** How far is last night from your normal, measured in your own usual swings? The night counts 60%, your last 7 days 40%.
3. **Weigh the signals** HRV, heart rate asleep, Sleep score and your check-in are put together. If one is missing, the others count more.
4. **Look for something unusual** If breathing rate, wrist temperature or blood oxygen clearly stand out, points go off. They never add any.
5. **Turn it into percent** An exactly normal night is 60%. From noon the number stays as it is.

| Part | Weight | How it counts |
|---|---|---|
| HRV asleep | 35% | Higher than usual adds points, up to a limit. Extremely high isn't better. |
| Heart rate asleep | 25% | Lower than usual adds points, higher takes some off. |
| Sleep score | 25% | Compared with your usual good nights. Too little sleep never becomes your normal, even when it happens often. |
| Your check-in | 15% | Energy, body and mood from 1 to 5. Without it the other three count more. |

Not included, and why:

- **Yesterday's Strain** It already shows in your pulse and HRV. Counting it again would take points off twice for the same training.
- **Your sleep debt** It belongs to Energy. Recovery only looks at how the night went.
- **Meditation** Studies found no reliable effect on resting HRV, so it gives no bonus.

Example: Everything as usual gives 60%. A slightly calmer pulse, a higher HRV and a good night give about 70%. A clearly higher pulse, a lower HRV and a short night together can end below 20%.

Engine: `recovery.v1`

Sources:

- [Doherty 2025: 14 recovery and readiness scores compared](https://doaj.org/article/e06b2cf2d8a0402d9af92b0a4c3cb1f9)
- [O'Grady 2024: HRV from Apple Watch compared with a chest strap](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC11478500/)
- [Saw 2016: how athletes feel says a lot](https://bjsm.bmj.com/content/50/5/281.short)
- [Pietilä 2018: alcohol and recovery in the first hours of sleep](https://www.pubmed.gov/29549064/)

## Sleep

*How good was this one night?*

1. **Find your night** Hera joins the sleep pieces from Apple Health to one night. It belongs to the day you wake up. When several devices recorded the same sleep, only one of them counts.
2. **Take your sleep need** Your goal or your sleep on free nights, a little more after active days and with sleep debt, less after naps.
3. **Rate five parts** Each part gets 0 to 100 points for itself.
4. **Put them together** The parts are weighed as listed below. If one can't be measured, the others share its weight.

| Part | Weight | How it counts |
|---|---|---|
| Duration | 40% | Full points from your sleep need up to two hours more. Every tenth that is missing costs 20 points of this part. |
| Sleeping through | 20% | Efficiency from 85%, up to 20 minutes awake and at most one longer awakening are very good. If nobody recorded your awakenings, only the efficiency counts. If only the sleep itself is known, this part is left out. |
| Timing | 10% | The middle of the night and your wake-up time against your usual ones, and your bedtime against the plan. The middle half an hour off gives 88, an hour 61. Waking up has 15 minutes for free. Earlier to bed costs nothing when you wake up as usual. |
| Deep and REM sleep | 25% | Whether their shares are in the healthy range, deep sleep 60% and REM sleep 40%. Below the range the points fall quickly: at three quarters of it 56 are left, at half 25. A watch only estimates both, so the trend says more than one night. |
| Falling asleep | 5% | 5 to 20 minutes are ideal. With Apple Watch alone this is often unknown and then left out. |

Not included, and why:

- **Heart rate and HRV** They say how your body recovered, so they belong to Recovery.
- **Sleep regularity** It describes two weeks and not one night. You find it as a chart of its own.
- **Older sleep debt** It raises tonight's need a little but takes no points off a good night.

Example: 7 h 30 min of sleep with a need of 8 h, 15 minutes awake and everything else as it should be give about 95%.

Engine: `sleep.serena.v4`

Sources:

- [National Sleep Foundation: what makes a good night](https://www.healio.com/news/primary-care/20170130/national-sleep-foundation-defines-what-makes-a-good-night-s-sleep)
- [Ohayon 2004: normal sleep from childhood to old age](https://pmc.ncbi.nlm.nih.gov/articles/PMC5841578/)
- [Apple: how the watch estimates sleep stages (PDF)](https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf)
- [Windred 2024: regular sleep in 61,000 people](https://academic.oup.com/sleep/article/47/1/zsad253/7280269)

## Stress

*How activated was your body while you weren't moving?*

1. **Your calm state** From up to 60 days Hera learns your pulse and HRV while you are awake and still.
2. **Pieces of 15 minutes** The day is cut into quarters of an hour. Pieces with movement, workouts and the 15 minutes afterwards are taken out.
3. **Compare each piece** Pulse higher or HRV lower than in your calm state gives a higher value. Calm sitting is about 25.
4. **The day's value** It is the average of all pieces, awake and asleep. It needs at least 2 hours of each.

| Part | Weight | How it counts |
|---|---|---|
| Heart rate | 60% | In studies it tells the most about activation, and the watch measures it often. |
| HRV | 40% | Where your watch measured it. Else the pulse counts alone. |

Not included, and why:

- **Movement** A raised pulse from walking or sport is Strain.
- **Tasks and focused work** They only count if your body reacts, and then the pulse shows it.
- **Your mood** The number can't tell joy from worry. You can note both in the journal.

Example: A calm night with 6 and a working day with 34 give a day's value of about 25.

Engine: `stress.v1`

Sources:

- [Kim 2018: stress and heart rate variability](https://pubmed.ncbi.nlm.nih.gov/29486547/)
- [University of Haifa: stress ratings and wearables](https://cris.haifa.ac.il/en/publications/assessing-stress-level-scores-against-wearables-driven-physiologi/)
- [Slow breathing: a review](https://link.springer.com/article/10.1007/s12671-023-02294-2)

## Energy

*How much is left in your tank?*

1. **Start with yesterday** What was left in the evening goes into the night with you.
2. **Sleep fills** The first hours fill most. Missing sleep from the last nights lowers the highest level, and a restless night fills less.
3. **Being awake empties** Every hour takes a little of what is left. After about 16 hours awake it goes faster.
4. **Effort costs extra** Strain, Stress above 25 and focused work take more. Calm rest halves the loss.

| Part | Weight | How it counts |
|---|---|---|
| Sleep | – | Fills the tank. Each hour of sleep debt lowers the ceiling by 2.5 points. |
| Being awake | – | The largest part of a normal day. |
| Strain | – | A Strain of 30% takes about a fifth of what is left, 75% almost half. |
| Stress | – | Only the part above 25, so a calm day costs nothing extra. |
| Focus time | – | About 2% per power hour from Theo, at most eight a day. |
| Mindful minutes | – | A small plus, at most 3 points a day. |

Not included, and why:

- **Your Recovery** It uses the same night. Counting it here would count the night twice.
- **Food and coffee** Both change how you feel, but nobody can say by how much for you.

Example: After 8 hours of good sleep you start the day at about 85 to 90%. After a normal working day with a walk about 30% are left.

Engine: `energy.v1`

Sources:

- [The two processes that control sleep](https://pmc.ncbi.nlm.nih.gov/articles/PMC4780325/figure/F2)
- [Van Dongen 2003: several short nights add up](https://pubmed.ncbi.nlm.nih.gov/12683469/)
- [Albulescu 2022: short breaks at work](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9432722/)
- [Garmin: Body Battery](https://www.garmin.com/en-SG/blog/body-battery/)

## Nutrition

*How good was your food today?*

1. **Collect your food** From Nina or Apple Health, never both for the same day.
2. **Make days comparable** Most parts are rated per 1,000 kcal or as a share of your energy. So a big eater isn't better or worse off.
3. **Rate up to 13 parts** What your log doesn't know is left out, and the rest counts more.
4. **Take alcohol off** 0.3 points per gram, at most 15 points.
5. **Close the day** During the day the score is provisional, without calories and protein. It is final when the day is over and enough was logged.

| Part | Weight | How it counts |
|---|---|---|
| Protein | 14% | 1.2 g per kilo of body weight, 1.6 g with regular strength training. |
| Fibre | 14% | At least 25 g a day. |
| Calories | 12% | How close you are to your goal, in both directions. |
| Sugar | 10% | Added sugar below 10% of your energy, better below 5%. Only 5 points if just total sugar is known. |
| Saturated fat | 8% | At most 10% of your energy, ideal up to 8%. |
| Salt | 8% | Measured as sodium, with some more room on training days. |
| Vegetables | 7% | 240 g a day are ideal. |
| Fruit | 5% | 160 g a day are ideal. |
| Whole grains | 5% | 75 to 90 g a day are ideal. |
| Red and processed meat | 5% | The less, the more points. |
| Good fats | 4% | More unsaturated than saturated fat, ideal from 2.5 times on. |
| Nuts and legumes | 4% | One portion a day is ideal. |
| Variety of plants | 4% | 30 different plants in a week are a good goal. |

Not included, and why:

- **Water** Your log rarely knows everything you drink, and thirst is a better guide.
- **Caffeine** It says nothing about the quality of your food. It has its own curve for the evening.
- **Glucose** A sensor shows many things at once: food, sleep, stress and movement.

Example: A usual mixed diet gives about 60. A day with porridge, lentils, plenty of vegetables, fruit and fish can reach 85 and more.

Engine: `nutrition.v1`

Sources:

- [World Health Organization: healthy diet](https://www.who.int/news-room/fact-sheets/detail/healthy-diet)
- [Healthy Eating Index 2020](https://epi.grants.cancer.gov/hei/hei-2020-table1.html)
- [Alternative Healthy Eating Index](https://pmc.ncbi.nlm.nih.gov/articles/PMC3738221/)
- [European Food Safety Authority: reference values](https://www.efsa.europa.eu/en/topics/topic/drv)

## Biological Age

*Which age do your values fit?*

1. **Start at your real age** If everything is typical for your age and sex, you stay there: 0 years difference.
2. **Look up each habit** Large studies show how steps, sleep or fitness go along with risk. Hera turns this into years.
3. **Take out what overlaps** Fit people often walk more and have a lower pulse. So that nothing counts twice, related items count less.
4. **Add blood, if you have it** Nine blood values are compared with what is typical for your age. They count fully for 3 months and then less, until nothing is left after a year.
5. **Say how sure it is** You see a likely range and a confidence. Below 40% there is no number.

| Part | Weight | How it counts |
|---|---|---|
| Sleep | – | Length and regularity of the last 28 days. |
| Activity | – | Steps, minutes in the heart rate zones and strength training. |
| Fitness | – | VO₂max, resting heart rate while awake and one body measure: waist, else body fat, else BMI. |
| Lifestyle | – | Food, smoking and alcohol. Alcohol never gives a bonus. |
| Blood and blood pressure | – | Nine common values, cholesterol, long-term sugar and the upper blood pressure value. |
| Background | – | Your answers about family, illnesses and how life feels. All of them are optional. |

Not included, and why:

- **HRV** The watch measures it differently than the studies did, and the resting pulse already says part of it. You see it anyway.
- **Daylight and stress of a day** There are no usable numbers yet on what they mean for years.
- **Good and bad days** Only averages over 28 days count. One party changes nothing.

Example: A person of 40 with 7,000 steps, average fitness and 7 hours of regular sleep stays near 40. With clearly better fitness, two strength sessions a week and good blood values it can be some years less.

Engine: `bioage.v1`

Sources:

- [Gompertz law: how risk grows with age](https://en.wikipedia.org/wiki/Gompertz%E2%80%93Makeham_law_of_mortality)
- [Levine 2018: PhenoAge, an age from nine blood values](https://pmc.ncbi.nlm.nih.gov/articles/PMC5940111/)
- [Mandsager 2018: fitness in 122,000 treadmill tests](https://pmc.ncbi.nlm.nih.gov/articles/PMC6324439/)
- [Paluch 2022: daily steps in 15 studies](https://pmc.ncbi.nlm.nih.gov/articles/PMC9289978/)
- [Cribb 2023: sleep regularity and health](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10666928/)

## Health Score

*How are Body, Mind and Soul doing?*

1. **Six weeks** I look at the last six weeks. Newer days count more.
2. **0 to 100 for each part** Each part gets 0 to 100 from curves with sources.
3. **What is missing** What I don't know has no weight. It isn't zero.
4. **One owner for each part** If Maria, George, Nina or Serena has a score, theirs counts.
5. **The weights** The weights are my choice. There is no study that fixes them.

| Part | Weight | How it counts |
|---|---|---|
| Body | 40% | Of this part sleep counts 25%, fitness 20%, movement and nutrition 15% each, Recovery 10%, body values 8%, alcohol and smoking 7%. |
| Mind | 30% | Of this part how you feel counts 55%, stress 30% and daylight 15%. |
| Soul | 30% | Of this part calm and meaning count 45%, people 40% and nature 15%. |

Not included, and why:

- **What is made of the same numbers** Strain, Energy, Biological Age, tasks and focus time: they are made of the same numbers.
- **Losing weight** Weight loss is never rewarded.

Example: Good sleep, 8,200 steps a day, regular training, a mood a little above the middle and few meetings with others give Body 80, Mind 68 and Soul 69. Together that is 73.

Engine: `health.v1`

Sources:

- [Doherty 2025: 14 recovery and readiness scores compared](https://doaj.org/article/e06b2cf2d8a0402d9af92b0a4c3cb1f9)
