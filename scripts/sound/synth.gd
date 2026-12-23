extends RefCounted
## Small sounds computed once at start instead of being stored: keys, footsteps, valves,
## splashes, the jetpack. Everything is mono 16 bit at RATE.

const RATE := 22050


static func sample(kind: String, seconds: float, random: RandomNumberGenerator) -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = RATE
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var frames := int(seconds*RATE)
	var overlap := 0
	if kind in ["hum","jet","hiss"]:
		wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wave.loop_end = frames
		overlap = int(RATE*.22)
	var preroll := PackedFloat32Array()
	preroll.resize(overlap)
	var pcm := PackedByteArray()
	pcm.resize(frames*2)
	var low := 0.0
	var mid := 0.0
	var body := 0.0
	var sub := 0.0
	var air := 0.0
	for i in frames+overlap:
		var t := float(i)/RATE
		var phase := TAU*t
		var noise := random.randf_range(-1,1)
		low += (noise-low)*.042
		mid += (noise-mid)*.23
		body += (low-body)*.055
		sub += (body-sub)*.009
		air += (mid-air)*.34
		var amplitude := 0.0
		match kind:
			"keys":
				amplitude = (.5*sin(phase*261.63)+.18*sin(phase*524.2)*exp(-4*t)+.06*sin(phase*788))*exp(-2.6*t)
			"pad":
				amplitude = (.27*sin(phase*261.3)+.27*sin(phase*262.0)+.07*sin(phase*523))*pow(sin(PI*t/seconds),2)
			"pluck":
				var string := phase*261.63
				amplitude = (.43*sin(string+.9*sin(2*string)*exp(-9*t))+.1*sin(3*string))*exp(-5*t)
			"brush":
				amplitude = (.64*(noise-mid)+.21*sin(phase*740))*exp(-27*t)
			"horn":
				amplitude=.52*tanh(1.6*sin(phase*(460-220*t))+.6*sin(phase*(695-327*t)))*smoothstep(0,.04,t)
			"boom":
				# A thump that slides down, a crack in front and a long roll behind it.
				amplitude = 1.1*sin(TAU*(34.*t+9.*(1.-exp(-7.*t))))*exp(-3.2*t)+.9*(noise-low)*exp(-34.*t)+(5.5*low+9.*body)*exp(-2.1*t)*smoothstep(0.,.05,t)
				amplitude = .8*tanh(1.5*amplitude)*smoothstep(seconds,seconds-.3,t)
			"clank":
				amplitude=(.42*sin(phase*1120)+.23*sin(phase*2431)+.14*noise)*exp(-14*t)
			"siren":
				# Two soft notes, down and up, twice.
				var beat := fmod(t,.46)
				var tone := phase*(523. if beat<.2 else 392.)
				amplitude = .4*(sin(tone)+.35*sin(2*tone))*smoothstep(0,.012,fmod(beat,.2))*exp(-7*fmod(beat,.2))*(1. if t<.9 else 0.)
			"hum":
				amplitude = .09*sin(phase*60)+.045*sin(phase*121)+1.4*body+.24*air
			"valve":
				amplitude = (.8*(mid-low)+.14*(noise-mid))*smoothstep(0,.09,t)*exp(-2*t)
			"press":
				for hit in [t,t-.29]:
					if hit>=0:
						amplitude += (.39*sin(TAU*hit*94)+1.1*air)*exp(-32*hit)*smoothstep(0,.004,hit)
						amplitude += (.14*sin(TAU*hit*418)+.055*sin(TAU*hit*714))*exp(-6*hit)
			"hoist":
				var motor := phase*98-36*sin(PI*t/seconds)
				amplitude = (.18*sin(motor)+.09*sin(motor*3)+.038*sin(motor*6)+body)*sin(PI*t/seconds)
			"scrape":
				var friction := phase*433+sin(phase*4)*2+sin(phase*21)
				amplitude = (.1*sin(friction)+.06*sin(friction*2.7)+mid)*sin(PI*t/seconds)
			"splash":
				# A hollow slap, then falling spray that thins out.
				var slap := .62*sin(phase*(82-38*t))*exp(-11*t)
				var spray := (1.3*(mid-low)+.5*(noise-mid))*exp(-3.2*t)*(.6+.4*sin(phase*7.3))
				amplitude = tanh(slap+spray+.35*air*exp(-1.6*t))*smoothstep(0,.006,t)
			"jet":
				# v18 jetpack: hissing gas over a small throaty rumble.
				var rumble := 4.2*(body-sub)*(.9+.1*sin(phase*7.3))
				amplitude = .62*(noise-mid)+.9*(mid-low)+rumble+.2*sin(phase*(88+6*sin(phase*2.1)))
			"hiss":
				# R-4 blocks: thin cold gas, no rumble, valves ticking underneath.
				amplitude = (.42*(noise-mid)+.55*(mid-low))*(.86+.14*sin(phase*22.5))
			"sneeze":
				# v18 jetpack: "pff ... pff ... PTCHOO" from an empty pack.
				for puff in [0.0,.16]:
					if t>=puff:
						amplitude += (.9*(mid-low)+.25*sin(TAU*(t-puff)*(260+500*(t-puff))))*exp(-30*(t-puff))*smoothstep(0,.006,t-puff)
				var blow := t-.36
				if blow>=0:
					amplitude += (.95*sin(TAU*blow*(150-90*blow))*exp(-9*blow)+1.6*(mid-low)*exp(-6*blow)
						+.16*sin(TAU*blow*(1250-700*blow))*exp(-5*blow))*smoothstep(0,.004,blow)
			"puff":
				# v18 jetpack: one dry cough of the nozzles.
				amplitude = (1.1*(mid-low)+.3*sin(phase*(210-260*t)))*exp(-24*t)*smoothstep(0,.004,t)
			"tube_run":
				# Something heavy starts high up in the pipe and rattles down, closer and closer.
				amplitude = .8*sin(phase*(64-26*t))*exp(-9*t)+.5*body*exp(-5*t)
				for hit in 9:
					var since := t-.1-.86*(1.-pow(1.-hit/9.,1.5))
					if since>=0:
						var tone := TAU*since*(312.+37.*((hit*5)%4))
						amplitude += (.1+.032*hit)*(sin(tone)+.6*sin(tone*2.76)+.8*air)*exp(-24*since)*smoothstep(0,.002,since)
				amplitude += 1.5*(low-body)*smoothstep(0,.7,t)*(1.-smoothstep(.82,1.1,t))
			"tube_hatch":
				# A latch, then compressed air and the hinges taking the weight.
				amplitude = (.34*sin(phase*196)+.2*sin(phase*611)+.5*mid)*exp(-38*t)
				amplitude += (.72*(mid-low)+.2*(noise-mid))*smoothstep(.02,.09,t)*exp(-4.2*t)
			"tube_thud":
				# Four tonnes meet a sprung steel plate; the springs answer.
				amplitude = 1.1*sin(phase*(66-30*minf(t,.4)))*exp(-8*t)+1.9*body*exp(-7*t)+.8*air*exp(-30*t)
				amplitude += .1*sin(phase*181+2.4*sin(phase*8.5))*exp(-6*t)*smoothstep(.03,.1,t)
			"tube_ptoo":
				# A very small part leaves a very large pipe.
				amplitude = .85*sin(TAU*(190*t+520*t*t))*exp(-19*t)+1.1*(mid-low)*exp(-15*t)+.4*sin(phase*92)*exp(-22*t)
			"tube_lift":
				# The empty telescope runs home.
				amplitude = (.13*sin(TAU*(120*t+150*t*t))+.05*sin(TAU*(360*t+450*t*t))+.5*(mid-low))*sin(PI*t/seconds)
				amplitude += (.3*sin(TAU*t*240)+.4*mid)*exp(-60*absf(t-seconds+.09))
			"step":
				# Padded sole: cushioned heel, then a soft roll onto the toe.
				var heel := (.49*sin(phase*(96-85*t))+.63*body)*exp(-22*t)
				var toe := (.24*air+.13*sin(phase*138))*exp(-34*absf(t-.071))
				amplitude = (heel+toe)*smoothstep(0,.014,t)
		if i<overlap:
			preroll[i] = amplitude
			continue
		if overlap==0:
			amplitude *= minf(1,minf(t/.004,(seconds-t)/.012))
		elif i>=frames:
			# Equal-power blend into the material immediately before loop start.
			var angle := PI*.5*(i-frames)/overlap
			amplitude = amplitude*cos(angle)+preroll[i-frames]*sin(angle)
		if kind in ["hum","press","jet","sneeze","tube_run","tube_thud","tube_ptoo"]:
			amplitude = tanh(amplitude)
		pcm.encode_s16((i-overlap)*2,int(clampf(amplitude,-1,1)*32767))
	wave.data = pcm
	return wave
