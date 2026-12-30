"""Phase 4: product analytics. Run from the repo root after notebook 02."""
import numpy as np, pandas as pd
END = pd.Timestamp('2024-10-10'); D = pd.Timedelta
def read(n, **k): return pd.read_csv(n, **k)
teams = read('data/cleaned/teams.csv', parse_dates=['created_at'])
users = read('data/cleaned/users.csv')
subs = read('data/cleaned/subscriptions.csv', parse_dates=['subscribe_at','disabled_at','trial_start_at'])
projects = read('data/cleaned/projects.csv')
tasks = read('data/cleaned/tasks.csv', usecols=['id','created_at','project_id','parent_id','is_container'])
for t in (projects, tasks): t['created_at'] = pd.to_datetime(t.created_at.str[:19])   # raw text ends in +00
ud = read('data/cleaned/user_day.csv', usecols=['user_id','team_id','work_date','hours'], parse_dates=['work_date'])
dec = read('data/declarations.csv', usecols=['date','duration','source','user_id','task_id','created_at'],
           dtype={'user_id':'category','task_id':'category','source':'category'})
dec['work_date'] = pd.to_datetime(dec.date, errors='coerce')
dec = dec[dec.work_date.between('2017-07-04', END) & (dec.duration>0) & (dec.duration<86_400*10**9)].copy()
dec['entered'] = pd.to_datetime(dec.created_at.str[:10])
dec['team_id'] = dec.user_id.astype(str).map(users.set_index('id').team_id)
dec = dec.drop(columns=['date','created_at','duration'])

print('\n--- 1. FUNNEL (teams created 2020-04-01 to 2024-09-01; product steps within 14 days)')
base = teams[teams.created_at.between('2020-04-01','2024-09-01')].set_index('id')
start = base.created_at.dt.normalize()
def within(df, datecol, days=14):
    s = df.team_id.map(start); x = df[(df[datecol] < s + D(days=days)) & s.notna()]
    return x
tk = tasks.merge(projects[['id','team_id']].rename(columns={'id':'project_id'}), on='project_id')
early = within(ud, 'work_date'); early = early[early.work_date >= early.team_id.map(start)]
steps = {'Team signed up': set(base.index),
         'Created a project': set(within(projects,'created_at').team_id),
         'Created a task': set(within(tk,'created_at').team_id),
         'Logged time': set(early.team_id),
         'Logged on 3+ days': set(early.groupby('team_id').work_date.nunique().loc[lambda s: s>=3].index)}
ever = set(subs[subs.subscribe_at.notna()].team_id)
alive = set(base.index)
for name, ids in steps.items():
    alive &= ids; print(f'{name:22s} {len(alive):5d} {len(alive)/len(base):6.1%}')
print(f'{"...and later subscribed":22s} {len(alive&ever):5d} {len(alive&ever)/len(base):6.1%}  | all subscribers in cohort: {len(set(base.index)&ever)}')

print('\n--- 2. ACTIVATION threshold test (days logged in first 7; paid-offer teams; subscribed after day 7 or never)')
s = subs[(subs.offer!='freemium') & (subs.trial_start_at <= END-D(days=30))].copy()
s['t0'] = s.trial_start_at.dt.normalize()
s = s[s.subscribe_at.isna() | (s.subscribe_at >= s.t0 + D(days=7))]
j = ud.merge(s[['team_id','t0']], on='team_id'); j = j[(j.work_date>=j.t0)&(j.work_date<j.t0+D(days=7))]
s['days'] = s.team_id.map(j.groupby('team_id').work_date.nunique()).fillna(0); s['conv'] = s.subscribe_at.notna()
for k in range(1,6):
    a = s.days>=k
    print(f'{k}+ days: reached {a.mean():.1%} | converted if reached {s.conv[a].mean():.1%} | if not {s.conv[~a].mean():.1%} | share of converters covered {a[s.conv].mean():.1%}')

print('\n--- 3. FEATURE ADOPTION, teams active in last 90 days')
r = dec[dec.work_date > END-D(days=90)]
active = set(r.team_id); n = len(active)
for src in ['app','bot','import','papi']:
    ids = set(r[r.source==src].team_id); print(f'source {src:7s} teams {len(ids):4d} {len(ids)/n:.1%}')
computed = projects[projects.has_budget.fillna(False).astype(bool)]
print(f'has any budgeted project: {len(active & set(computed.team_id))/n:.1%}')
print(f'uses subtasks/containers: {len(active & set(tk[tk.parent_id.notna()].team_id))/n:.1%}')

print('\n--- 4. SOURCE: user engagement and logging delay, last 90 days')
g = r.groupby(['user_id','source'], observed=True).size().unstack(fill_value=0)
kind = pd.Series(np.select([(g.get('bot',0)/g.sum(1))>=0.8, (g.get('app',0)/g.sum(1))>=0.8], ['mostly bot','mostly app'], 'mixed/other'), index=g.index.astype(str))
days = r.groupby(r.user_id.astype(str)).work_date.nunique()
print(pd.DataFrame({'kind':kind,'days':days}).groupby('kind').days.agg(['size','median']))
lag = (r.entered - r.work_date).dt.days
print(r.assign(lag=lag).groupby('source', observed=True).lag.agg(entries='size', median='median',
      within_1_day=lambda x: round(100*x.between(0,1).mean(),1), over_7_days=lambda x: round(100*(x>7).mean(),1)))

print('\n--- 5. PROJECT/TASK INTERACTION, last 90 days')
r2 = r.merge(tasks[['id','project_id']].rename(columns={'id':'task_id'}).astype({'task_id':str}), on='task_id')
pu = r2.groupby(r2.user_id.astype(str)).agg(tasks=('task_id','nunique'), projects=('project_id','nunique'))
print('per active user (median):', pu.median().to_dict())
pp = r2.groupby('project_id').user_id.nunique()
print(f'projects with time logged: {len(pp)} | only one contributor: {(pp==1).mean():.1%} | median contributors: {pp.median()}')
logged = set(tasks[tasks.id.isin(dec.task_id.unique().astype(str))].project_id)
print(f'all projects never receiving a time entry: {1-projects.id.isin(logged).mean():.1%}')

print('\n--- 6. LOST vs ACTIVE subscribers: first 30 days after subscribing (time/budget, subscribed 30+ days before end)')
c = subs[subs.subscribe_at.notna() & subs.offer.isin(['time','budget']) & subs.status.isin(['active','disabled'])].copy()
c['t0'] = c.subscribe_at.dt.normalize(); c = c[c.t0 <= END-D(days=30)]
c = c[(c.status=='active') | (c.disabled_at >= c.t0+D(days=30))]
j = dec.merge(c[['team_id','t0']], on='team_id'); j = j[(j.work_date>=j.t0)&(j.work_date<j.t0+D(days=30))]
m = j.groupby('team_id').agg(users=('user_id','nunique'), days=('work_date','nunique'),
      bot=('source', lambda x:(x=='bot').any()), imp=('source', lambda x:(x=='import').any()))
c = c.join(m, on='team_id').fillna({'users':0,'days':0,'bot':False,'imp':False})
print(c.groupby('status').agg(teams=('team_id','size'), median_users=('users','median'), median_days=('days','median'),
      pct_silent=('users', lambda x:100*(x==0).mean()), pct_one_user=('users', lambda x:100*(x==1).mean()),
      pct_bot=('bot','mean'), pct_import=('imp','mean')).T.round(2))
