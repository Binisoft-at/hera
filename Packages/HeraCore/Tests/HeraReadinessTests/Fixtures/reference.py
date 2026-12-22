"""Second implementation of the Recovery, Stress, Energy and body-signal formulas, straight from their written spec.
Writes reference.json with made-up data; ReferenceTests.swift compares every number. Run: python3 reference.py"""
import json, math, random, statistics as st

clip = lambda x, a, b: max(a, min(b, x))
sigmoid = lambda x: 1 / (1 + math.exp(-x))

class Base:
    def __init__(s, values, prior):
        s.n = len(values); s.med = st.median(values)
        raw = 1.4826 * st.median([abs(v - s.med) for v in values])
        s.s = math.sqrt((14 * prior ** 2 + s.n * raw ** 2) / (14 + s.n)); s.p = s.s * math.sqrt(1 + math.pi / (2 * s.n))
    def z(s, x): return (x - s.med) / s.p

def mixed(today, base, week):
    if len(week) < 3: return base.z(today)
    return .6 * base.z(today) + .4 * (st.mean(week) - base.med) / (.5 * base.s)

def recovery(days, d):
    now = days[d]
    if now is None: return None
    past = lambda key, a, b: [days[i][key] for i in range(max(0, a), b) if days[i] and days[i].get(key) is not None]
    prior = dict(hr=2.5, hrv=.21, rr=.5, temp=.2, spo2=1.)
    def compare(key, least):
        values = past(key, d - 60, d)
        if now.get(key) is None or len(values) < least: return None
        return now[key], Base(values, prior[key]), past(key, d - 6, d) + [now[key]]
    g, w, e, n = {}, {}, {}, []
    hr, hrv = compare('hr', 3), compare('hrv', 3)
    if hr: g['hr'] = clip(-mixed(*hr), -3, 2); w['hr'] = .25; e['hr'] = .3; n.append(hr[1].n)
    if hrv:
        x = clip(mixed(*hrv), -3, 1.5)
        if x < 0 and g.get('hr', 0) >= 1: x *= .5
        k, sw = now['readings'], now['spread'] if now['readings'] >= 3 else .3
        g['hrv'] = x; w['hrv'] = .35 * clip(hrv[1].s ** 2 / (hrv[1].s ** 2 + sw ** 2 / k), .2, 1)
        e['hrv'] = .6 * sw / (math.sqrt(k) * hrv[1].s); n.append(hrv[1].n)
    if now.get('sleep') is not None:
        old = past('sleep', d - 60, d)
        center = (14 * 80 + (len(old) * max(80, st.median(old)) if old else 0)) / (14 + len(old))
        spread = max(8.5, 1.4826 * st.median([abs(v - st.median(old)) for v in old]) if old else 0)
        g['sleep'] = clip((now['sleep'] - center) / spread, -3, 2); w['sleep'] = .25; e['sleep'] = .45
    if len(g) < 2 or not ('hr' in g or 'hrv' in g): return None
    coverage = sum(w.values()) / .85
    if now.get('check') is not None:
        old = past('check', d - 60, d)
        g['check'] = clip((now['check'] - (21 + sum(old)) / (7 + len(old))) / .7, -3, 2); w['check'] = .15; e['check'] = .5
    share = {k: v / sum(w.values()) for k, v in w.items()}
    pen = {}
    for key in ('rr', 'temp'):
        c = compare(key, 7)
        if c: pen[key] = -.5 * clip(c[1].z(c[0]) - 1.5, 0, 2)
    c = compare('spo2', 7)
    if c: pen['spo2'] = -.25 * clip(-c[1].z(c[0]) - 2, 0, 2) if c[0] < 94 else 0
    certainty = coverage * math.sqrt(min(1, min(n) / 28)) * (.9 + .1 * len(pen) / 3)
    if sum(pen.values()) < -1.5: f = -1.5 / sum(pen.values()); pen = {k: v * f for k, v in pen.items()}
    total = sum(share[k] * g[k] for k in g) + sum(pen.values())
    curve = lambda x: 100 * sigmoid(math.log(1.5) + 1.2 * x)
    se = math.sqrt(sum((share[k] * e[k]) ** 2 for k in g))
    return dict(score=clip(curve(total), 1, 99), low=curve(total - se), high=curve(total + se), certainty=certainty, parts=g)

def body(days, d):
    now = days[d]
    if now is None: return None
    rules = dict(hr=(2.5, 2, 1, 1), rr=(.5, .6, 1, 1), temp=(.2, .2, 1, 1), hrv=(.21, .105, .5, -1))
    e = {}
    for key, (prior, least, share, sign) in rules.items():
        old = [days[i][key] for i in range(max(0, d - 60), d) if days[i] and days[i].get(key) is not None]
        if now.get(key) is None or len(old) < 14: continue
        b = Base(old, prior)
        e[key] = share * clip(sign * b.z(now[key]) - 1, 0, 3) if sign * (now[key] - b.med) >= least else 0
    return None if len([k for k in e if k != 'hrv']) < 2 else sum(e.values())

def stress(hr, hrv, r):
    z = (hr - r['hr']) / r['hrSD']
    a = z if hrv is None else .6 * z - .4 * (math.log(hrv) - r['hrv']) / r['hrvSD']
    return 100 / (1 + 3 ** (1 - clip(a, -3, 4)))

def energy(E, awake, day):
    full, credit = 100 - 2.5 * clip(day['debt'], 0, 8), 0
    out, lost = [], dict(charge=0, awake=0, stress=0, strain=0, focus=0)
    for b in day['bins']:
        s = b['s']
        if b['kind'] == 'asleep':
            awake = 0; c = .8 if s is None else clip((45 - s) / 40, .2, 1)
            if E < full: n = full - (full - E) * math.exp(-c * .25 / 4.2); lost['charge'] += n - E; E = n
        else:
            base = 1 / 18.2 * (1.5 if awake >= 15.84 else 1); extra = 0
            if b['kind'] == 'still' and s is not None:
                if s < 25: base *= .5 + .5 * s / 25
                extra = .06 * clip((s - 25) / 50, 0, 1.5)
            f = 1 - b['mindful'] / 15
            terms = dict(awake=base * f * .25, stress=extra * f * .25, strain=.008 * b['strain'], focus=.02 * b['focus'])
            loss = E * (1 - math.exp(-sum(terms.values())))
            for k, v in terms.items(): lost[k] += loss * v / sum(terms.values()) if sum(terms.values()) else 0
            E -= loss; add = min(.1 * b['mindful'], 3 - credit, 100 - E); credit += add; E += add; awake += .25
        out.append(E)
    return E, awake, out, dict(lost, mindful=credit)

if __name__ == '__main__':
    rnd = random.Random(20_26)
    some = lambda p, v: v if rnd.random() < p else None
    days = []
    for d in range(130):
        if rnd.random() < .07: days.append(None); continue
        ill = 2.5 if d in (90, 91, 92) else 0
        k = rnd.randint(1, 9)
        days.append(dict(hr=some(.95, rnd.gauss(55, 2.6) + 3 * ill), hrv=some(.93, rnd.gauss(math.log(44), .17) - .12 * ill), readings=k,
                         spread=rnd.uniform(.1, .5), rr=some(.9, rnd.gauss(14.7, .45) + .6 * ill), temp=some(.8, rnd.gauss(35.3, .2) + .2 * ill),
                         spo2=some(.8, rnd.gauss(95.5, 1) - ill), sleep=some(.95, clip(rnd.gauss(84, 9), 0, 100)),
                         check=some(.6, rnd.randint(3, 15) / 3)))
    ref = dict(hr=68, hrSD=8, hrv=math.log(35), hrvSD=.35)
    points = [dict(hr=h, hrv=v, value=stress(h, v, ref)) for h, v in
              ((rnd.uniform(40, 130), some(.6, rnd.uniform(8, 120))) for _ in range(60))]
    E, awake, chain = 50, 0, []
    for _ in range(12):
        sleep = rnd.randint(18, 38); night = [dict(kind='asleep', s=some(.9, rnd.uniform(1, 40)), strain=0, focus=0, mindful=0) for _ in range(sleep)]
        for _ in range(rnd.randint(52, 80)):
            kind = rnd.choices(('still', 'activity', 'noData'), (8, 2, 1))[0]
            night.append(dict(kind=kind, s=some(.95, rnd.uniform(1, 96)) if kind == 'still' else None,
                              strain=rnd.uniform(0, 6) if kind == 'activity' else rnd.choice((0, 0, .3)),
                              focus=rnd.choice((0, 0, .3)), mindful=rnd.choice((0,) * 12 + (5, 15)) if kind == 'still' else 0))
        day = dict(debt=rnd.choice((0, 0, 1.5, 5, 12)), bins=night)
        E, awake, values, flows = energy(E, awake, day)
        chain.append(dict(day, end=E, hoursAwake=awake, values=values, flows=flows))
    result = dict(nights=days, recovery=[recovery(days, d) for d in range(len(days))], body=[body(days, d) for d in range(len(days))],
                  stress=dict(reference=ref, points=points), energy=chain)
    short = lambda o: float(f'{o:.12g}') if isinstance(o, float) else {k: short(v) for k, v in o.items()} if isinstance(o, dict) \
        else [short(v) for v in o] if isinstance(o, list) else o
    json.dump(short(result), open('reference.json', 'w'), separators=(',', ':'))
