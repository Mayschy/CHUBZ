B=.55848; FPS=30
# scene, start beat, end beat, first frame in the film, exposure, saturation
PLAN=[('dawn',0,6,6,1.12,1.08),('wake',6,10,2,.92,1.0),('engines',10,13,2,.98,1.05),('nerves',13,16,4,.86,1.0),
('liftoff',16,20,4,1.0,1.08),('cockpit',20,21.5,4,1.0,1.05),('climb',21.5,24.5,6,.98,1.15),('volcano',24.5,29,5,1.0,1.10),('lava',29,31,6,1.10,1.15),
('stage',31,34,4,1.0,1.08),('aurora',34,37,6,1.12,1.08),('dance',37,39.5,4,.98,1.05),('arcade',39.5,41,2,1.0,1.08),('vista',41,43,2,1.0,1.05),
('tether',43,48,4,1.08,1.08),('orbiting',48,50.5,2,1.08,1.08),('fog',50.5,54,4,1.06,1.0),('ice',54,56,2,.94,1.05),
('touchdown',56,60,4,1.05,1.05),('steps',60,62,4,.98,1.05),('inferno',62,63,6,.86,1.05),('crash',63,65,0,1.0,1.08),('finale',65,72,4,1.0,1.05)]
FIRST={'volcano':4,'lava':6}
fr=lambda b: round(b*B*FPS)
TOTAL=fr(72)
if __name__=='__main__':
    for n,a,b,o,*_ in PLAN: print(n,fr(a),fr(b),'needs',fr(b)-fr(a)+o+10)
