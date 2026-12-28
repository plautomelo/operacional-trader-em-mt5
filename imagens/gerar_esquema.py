import numpy as np, matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

def ema(x,n):
    a=2/(n+1); o=np.empty_like(x); o[0]=x[0]
    for i in range(1,len(x)): o[i]=a*x[i]+(1-a)*o[i-1]
    return o
def sma(x,n):
    o=np.full_like(x,np.nan)
    c=np.cumsum(np.insert(x,0,0)); o[n-1:]=(c[n:]-c[:-n])/n; return o

def serie(seed=3,queda=10,sobe=6):
    # fundo duplo: 1o fundo (MACD no extremo) -> repique -> 2o teste da zona (rejeicao)
    rng=np.random.default_rng(seed)
    alvo=np.concatenate([np.linspace(3640,3668,60), np.linspace(3668,3640,36), np.linspace(3640,3600,queda),
                         np.linspace(3600,3609,3), np.linspace(3609,3601,sobe), np.linspace(3601,3638,34)])
    n=len(alvo); c=alvo+rng.normal(0,0.9,n); c[0]=alvo[0]
    o=np.r_[c[0],c[:-1]]+rng.normal(0,.2,n)
    h=np.maximum(o,c)+abs(rng.normal(0.8,.3,n)); l=np.minimum(o,c)-abs(rng.normal(0.8,.3,n))
    return o,h,l,c

import itertools
zona_baixo,zona_alto=3598.5,3603.5
def macd_niv(c):
    m_=ema(c,12)-ema(c,26); inf_=np.full_like(m_,np.nan)
    for i in range(60,len(m_)): inf_[i]=-np.percentile(np.abs(m_[max(0,i-200):i]),85)
    return m_,inf_
best=None
for seed,queda,sobe in itertools.product(range(1,400),(14,16,18,20,24),(2,3,4,5,6)):
    o,h,l,c=serie(seed,queda,sobe)
    fim2=96+queda+3+sobe
    m_,inf_=macd_niv(c)
    for i in range(fim2-1,fim2+3):
        # MACD volta para dentro do nivel + vela verde que abre perto/abaixo da zona e fecha acima dela
        if m_[i-1]<inf_[i-1] and m_[i]>=inf_[i] and c[i]>o[i] and c[i]>zona_alto+0.5 and o[i]<c[i]-0.8 and min(c[i-4:i])<zona_alto+1.5:
            sc=c[i]-o[i]
            if best is None or sc>best[0]: best=(sc,seed,queda,sobe,i)
print('melhor',best)
_,seed,queda,sobe,ir=best
o,h,l,c=serie(seed,queda,sobe)
# so pavios (nao alteram o MACD, que usa fechamentos): fundo e rejeicao tocam/penetram a zona
for k in range(ir-6,ir+1):
    if l[k]<zona_alto+1.5: l[k]=min(l[k],zona_baixo+0.3)
l[ir]=zona_baixo-2.8
l[ir-1]=min(l[ir-1],zona_baixo+0.5)
h=np.maximum(h,np.maximum(o,c)+.2); l=np.minimum(l,np.minimum(o,c)-.2)
n=len(c)

def indicadores(o,h,l,c):
    m=ema(c,12)-ema(c,26); s=ema(m,9)
    ma=(sma(h,55),sma(o,55),sma(l,55))
    sup=np.full_like(m,np.nan); inf=np.full_like(m,np.nan)
    for i in range(60,len(m)):
        j=np.abs(m[max(0,i-200):i]); q=np.percentile(j,85); sup[i]=q; inf[i]=-q   # niveis simetricos
    return m,s,ma,sup,inf

def desenhar(ax,axm,o,h,l,c,tit,compra,ir,zb,za):
    m,s,ma,sup,inf=indicadores(o,h,l,c)
    x=np.arange(len(c)); ini=40
    for i in range(ini,len(c)):
        cor='#26d07c' if c[i]>=o[i] else '#ef4b4b'
        ax.plot([i,i],[l[i],h[i]],color=cor,lw=1); ax.add_patch(Rectangle((i-.3,min(o[i],c[i])),.6,max(abs(c[i]-o[i]),.15),color=cor))
    for k,(a,col,nm) in enumerate(zip(ma,['#7cfc00','#ffd400','#ff4040'],['MM55 máx','MM55 abertura','MM55 mín'])):
        ax.plot(x[ini:],a[ini:],color=col,lw=1.1,label=nm)
    ax.add_patch(Rectangle((ini,zb),len(c)-ini,za-zb,color='#2f7a4f' if compra else '#8a3b3b',alpha=.45,lw=0))
    ax.text(ini+1,za+(.5 if compra else .5),('ZONA DE SUPORTE (chão) — 13 visitas' if compra else 'ZONA DE RESISTÊNCIA (teto) — 13 visitas'),color='#9be3b4' if compra else '#f0a0a0',fontsize=8,va='bottom')
    # escada (espacamento = max(largura, 0.4 ATR))
    atr=np.mean(h[ini:ir]-l[ini:ir]); e=max(za-zb,.4*atr)
    E1=za if compra else zb
    E2=E1-e if compra else E1+e; E3=E2-e if compra else E2+e
    stop=E3-.5*e if compra else E3+.5*e
    meta=E1+1.5*e*(2.0) if compra else E1-1.5*e*(2.0)
    for nome,v,col in [('E1  0,01 lote',E1,'#ffd400'),('E2  0,02',E2,'#ffd400'),('E3  0,06',E3,'#ffd400'),('STOP',stop,'#ff4040'),('META',meta,'#26d07c')]:
        ax.hlines(v,ir,len(c)-1,color=col,lw=1.4); ax.text(len(c)-.5,v,f'{nome} @{v:.1f}',color=col,fontsize=7.5,va='center')
    ax.annotate('',xy=(ir,E1),xytext=(ir,E1+(5 if compra else -5)),arrowprops=dict(arrowstyle='->',color='white'))
    # marcacoes de confluencia
    ya=l[ir] if compra else h[ir]; off=-6 if compra else 6
    ax.annotate('①',xy=(ir,(zb+za)/2),xytext=(ir-22,(zb+za)/2+(-9 if compra else 9)),color='white',fontsize=13,arrowprops=dict(arrowstyle='-',color='white',lw=.6))
    ax.annotate('③',xy=(ir,ya),xytext=(ir+4,ya+off*1.2),color='white',fontsize=13,arrowprops=dict(arrowstyle='-',color='white',lw=.6))
    k=ir-1
    ax.annotate('④',xy=(ir-3,ma[1][ir-3]),xytext=(ir-32,ma[1][ir-3]+(-9 if compra else 9)),color='white',fontsize=13,arrowprops=dict(arrowstyle='-',color='white',lw=.6))
    ax.set_xlim(ini,len(c)+20); axm.set_xlim(ini,len(c)+20)
    ax.set_title(tit,color='white',fontsize=11,loc='left'); ax.legend(loc='upper left' if compra else 'lower left',fontsize=7,facecolor='#111',labelcolor='white',framealpha=.7)
    # macd
    axm.bar(x[ini:],(m-s)[ini:],color=['#3c9b62' if v>=0 else '#c0504d' for v in (m-s)[ini:]],width=.7)
    axm.plot(x[ini:],m[ini:],color='#3b8bff',lw=1.1); axm.plot(x[ini:],s[ini:],color='#ff9f1a',lw=1.1)
    axm.plot(x[ini:],sup[ini:],color='#ffd400',ls=':',lw=1.1); axm.plot(x[ini:],inf[ini:],color='#ffd400',ls=':',lw=1.1)
    axm.axhline(0,color='#555',lw=.6)
    axm.annotate('②',xy=(ir-1,m[ir-1]),xytext=(ir-24,m[ir-1]+(1.2 if compra else -1.2)),color='white',fontsize=13,arrowprops=dict(arrowstyle='-',color='white',lw=.6))
    axm.text(ini+1,axm.get_ylim()[1]*.85,'MACD 12/26/9 + níveis ±',color='#aaa',fontsize=7.5)
    return m,sup,inf

def estilo(ax):
    ax.set_facecolor('black'); [sp.set_color('#444') for sp in ax.spines.values()]
    ax.tick_params(colors='#aaa',labelsize=7); ax.yaxis.tick_right()

fig=plt.figure(figsize=(17,10.5),facecolor='#0b0b0b')
gs=fig.add_gridspec(2,2,height_ratios=[3,1.1],hspace=.06,wspace=.18,left=.03,right=.93,top=.88,bottom=.2)
# COMPRA
axp=fig.add_subplot(gs[0,0]); axm=fig.add_subplot(gs[1,0],sharex=axp)
m,sup,inf=desenhar(axp,axm,o,h,l,c,'COMPRA (ALTA) — suporte + MACD no extremo + rejeição',True,ir,zona_baixo,zona_alto)
estilo(axp); estilo(axm); plt.setp(axp.get_xticklabels(),visible=False)
print('compra: MACD[ir-1]=%.2f nivel inf=%.2f ; MACD[ir]=%.2f nivel inf=%.2f'%(m[ir-1],inf[ir-1],m[ir],inf[ir]))
# VENDA (espelho do mesmo cenario)
P=7270.0
o2,h2,l2,c2=P-o,P-l,P-h,P-c
ax2=fig.add_subplot(gs[0,1]); axm2=fig.add_subplot(gs[1,1],sharex=ax2)
m2,sup2,inf2=desenhar(ax2,axm2,o2,h2,l2,c2,'VENDA (BAIXA) — resistência + MACD no extremo + rejeição',False,ir,P-zona_alto,P-zona_baixo)
estilo(ax2); estilo(axm2); plt.setp(ax2.get_xticklabels(),visible=False)
fig.suptitle('Como a confluência apareceria no XAUUSD — ESQUEMA ILUSTRATIVO (preços inventados; MM e MACD calculados sobre eles)',color='white',fontsize=13,y=.96)
fig.text(.03,.135,
 "① ZONA forte (≥2 visitas): o preço volta a um lugar que já reagiu antes.        ② MACD no EXTREMO e voltando para dentro dos níveis (alerta de esgotamento).\n"
 "③ VELA DE REJEIÇÃO fechada: pavio dentro/além da zona e fechamento de volta fora dela (só então entra a E1).\n"
 "④ CANAL MM55: aqui o preço está do lado OPOSTO do canal = repique CONTRA a tendência (lote menor, risco ≤0,25%). Com o preço do mesmo lado do canal e puxando de volta a ele, o canal fica a favor.\n"
 "Escada: E1 na borda da zona (0,01) · E2 (0,02) · E3 (0,06) espaçadas no mínimo 0,4 ATR · STOP além da E3 · META limitada pela próxima zona contrária.  SEM os ①②③ juntos: NÃO ENTRA.",
 color='#ddd',fontsize=9.2,va='top',linespacing=1.6)
fig.text(.03,.012,"Atenção: é desenho didático. Não prova que a regra dá lucro — isso só a medição em dados reais mostra. Somente demo.",color='#ff9f1a',fontsize=9.5)
fig.savefig('/home/user/operacional-trader-em-mt5/imagens/confluencia_compra_venda.png',dpi=110,facecolor=fig.get_facecolor())

m_chk,inf_chk=macd_niv(c)
print('MACD[ir-1]=%.2f lvl %.2f | MACD[ir]=%.2f lvl %.2f | close[ir]=%.1f open[ir]=%.1f'%(m_chk[ir-1],inf_chk[ir-1],m_chk[ir],inf_chk[ir],c[ir],o[ir]))
j=range(ir-4,ir+3)
print('janela', [(i,round(m[i],2),round(inf[i],2)) for i in j])
ev=[i for i in range(61,len(m)) if m[i-1]<inf[i-1] and m[i]>=inf[i]]
print('eventos de esgotamento de baixa nas barras:',ev,'ir=',ir)
