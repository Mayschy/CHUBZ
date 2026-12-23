extends RefCounted
## Buffered network samples. A sample is [time, ...]; a list is sorted by time.
## The receivers draw a moment in the past, between two samples.


## Steady local clock, seconds.
static func now() -> float:
	return Time.get_ticks_usec()/1000000.0


## Appends `sample` unless it is late, keeping the newest `limit`.
static func push(list: Array, sample: Array, limit: int) -> void:
	if not list.is_empty() and list.back()[0]>=sample[0]:
		return
	list.append(sample)
	if list.size()>limit:
		list.pop_front()


## [a, b, weight] around time t; a == b outside the samples.
static func around(list: Array, t: float) -> Array:
	if t<=list[0][0]: return [list[0],list[0],0.0]
	for k in range(list.size()-1,-1,-1):
		if list[k][0]<=t:
			if k==list.size()-1: return [list[k],list[k],0.0]
			var a: Array = list[k]
			var b: Array = list[k+1]
			return [a,b,(t-a[0])/maxf(b[0]-a[0],.0001)]
	return [list[0],list[0],0.0]


## Planet coordinates between a and b, in float64.
static func mix(a: PackedFloat64Array, b: PackedFloat64Array, w: float) -> PackedFloat64Array:
	return PackedFloat64Array([a[0]+(b[0]-a[0])*w,a[1]+(b[1]-a[1])*w,a[2]+(b[2]-a[2])*w])
