shader_type canvas_item;
render_mode unshaded;

// 裁成局部四边形，透明区以外不执行像素计算。时间由物理步提供，暂停时风也停。
uniform int kind = 0;
uniform float age = 0.0;
uniform float release = 0.0;
uniform float pulse = 0.0;

float hash(vec2 x) {
	vec3 p = fract(x.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x+p.y)*p.z);
}

float noise2(vec2 p) {
	vec2 q = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(hash(q),hash(q+vec2(1.,0.)),f.x),
		mix(hash(q+vec2(0.,1.)),hash(q+vec2(1.)),f.x),f.y);
}

float bloom(float x) {
	return exp(-x*x);
}

// 护盾。外缘偏暖，内壁偏蓝。破裂时从上缘开始松散，中央保留人物。
vec4 guard(vec2 p) {
	float rise = smoothstep(0.,0.10,age);
	float flash = max(1.-smoothstep(0.02,0.24,age),pulse);
	p *= 1.24/(0.81+0.19*rise+0.09*release);
	float r = length(p);
	vec2 dir = p/max(0.001,r);
	float n = noise2(dir*5.+vec2(age*3.,-age*2.));
	float edge = 1.-r+(n-0.5)*(0.012+release*0.19);
	float inner = smoothstep(-0.012,0.045,edge);
	float ripple = noise2(dir*13.+vec2(-age*4.,r*8.));
	float rim = bloom(edge*62.)*(0.60+0.46*n);
	float shine = pow(max(0.,dot(dir,vec2(-0.72,-0.69))),9.);
	float streak = 0.5+0.5*sin(dir.x*6.-dir.y*3.+age*9.+n*4.);
	float shell = (0.08+(0.22+0.39*ripple)*bloom(edge*5.8)+0.18*flash)*inner;
	float sheen = bloom((edge-0.055)*13.)*(0.24+0.48*shine+0.27*streak);
	float skirt = bloom((edge-0.11)*41.)*smoothstep(0.12,0.88,dir.y+0.24*streak);
	float mask = 1.-smoothstep(0.67,1.1,release*1.45-dir.y*0.24+(n-0.5)*0.54);
	vec3 base = mix(vec3(0.10,0.58,0.99),vec3(0.86,0.94,0.80),clamp(0.56-dir.y*0.8,0.,1.));
	vec3 c = mix(base,vec3(1.),clamp(rim+shine*0.6+sheen*0.74+flash*0.75,0.,1.));
	float a = shell+0.71*rim+0.43*sheen+skirt*0.6+bloom(edge*10.)*(0.13+0.38*flash);
	return vec4(c,min(a*(0.62+0.41*n+0.27*shine+0.18*flash),1.)*mask*(1.-release*release));
}

// 两层积风。下方的涡眼和两侧逆向掠过的气流，分开计算避免盖住脸。
vec4 charged(vec2 p) {
	float h = (0.73-p.y)*0.62;
	float x = p.x+0.08*sin(7.*h+age*6.);
	float swirl = x*5.+2.7*sin(3.7*h-age*6.)+0.55*sin(10.*h+age*5.);
	float mist = noise2(vec2(swirl,h*2.4-age*3.5));
	float strand = noise2(vec2(swirl*2.6,h*3.-age*6.));
	float fleck = noise2(vec2(swirl*4.5,h*7.-age*5.));
	float shell = abs(x)-(0.31+0.27*h+0.1*sin(8.*h-age*7.))+(strand-0.5)*0.13;
	float core = bloom(shell*8.)*(0.1+0.46*mist+strand*0.29+0.32*fleck);
	float flame = (smoothstep(0.,0.21,h)*(1.-smoothstep(0.40,1.,h+0.32*(0.5-mist))));
	float fog = bloom(length(vec2(p.x*1.9,(p.y-0.38)*2.3)))*(0.21+mist*0.43);
	float spine = bloom(shell*32.)*smoothstep(0.45,0.83,strand);
	vec3 c = mix(vec3(0.09,0.58,0.94),vec3(0.64,1.,1.),clamp(0.25+mist*0.46+spine,0.,1.));
	float a = (core+spine*0.64)*flame+fog;
	return vec4(c,min(0.94,a)*(1.-release)*(1.-smoothstep(0.85,1.,abs(p.x))));
}

// 旋风由一个有厚度的锥面和前后两面分开的螺旋光带组成。
vec4 cyclone(vec2 p) {
	float h = (0.83-p.y)/1.62;
	float bend = 0.21*h+0.041*sin(h*8.-age*12.);
	float x = p.x+bend;
	float w = max(0.12,0.13+h*0.61+0.026*sin(h*15.-age*19.));
	float u = x/w;
	float z = sqrt(max(0.,1.-u*u));
	float n = noise2(vec2(u*2.+age*3.,h*5.-age*4.));
	float mask = smoothstep(-0.035,0.034,h)*(1.-smoothstep(0.73,1.07,h+n*0.065));
	float wall = 1.-smoothstep(0.93,1.06,abs(u));
	float phase = h*4.6-age*2.3+0.04*sin(h*16.+age*9.);
	float theta = asin(clamp(u,-1.,1.))/6.283185;
	float front = abs(fract(phase+theta-z*0.40+0.5)-0.5);
	float back = abs(fract(phase-theta+z*0.29)-0.5);
	float glint = 0.5+0.5*cos(theta*12.0+age*16.+h*7.);
	float arc = (0.28*bloom(front*4.6)+bloom(front*19.)*0.69)*(0.34+glint*0.92);
	float thread = bloom((front-0.14)*36.)*n*0.57;
	float far_arc = 0.35*bloom(back*10.);
	float surface = (0.08+n*0.24+arc+thread+far_arc+0.27*pow(abs(u)*wall,5.))*wall;
	float foot = bloom(length(vec2(x*4.9,(h-0.035)*6.)));
	float haze = bloom((abs(x)-w)*9.)*(0.19+0.26*n);
	vec3 c = mix(vec3(0.07,0.35,0.88),vec3(0.12,0.98,1.),1.-smoothstep(0.,0.88,h));
	c = mix(c,vec3(0.93,1.,1.),clamp(arc*0.92+foot*0.58+n*0.16,0.,1.));
	float a = mask*(surface+haze)+0.53*foot;
	return vec4(c,min(1.,a)*(1.-release)*(1.-smoothstep(0.88,1.,abs(p.x))));
}

// 风墙以倾斜底线模拟纵深，向上的风束在末端分叉并逐渐消失。
vec4 barrier(vec2 p) {
	float x = p.x*1.5;
	float h = (0.72-p.y+0.26*x)/1.46;
	x += 0.24*sin(h*4.)-0.19*h+0.047*sin(h*9.-age*5.);
	float warp = noise2(vec2(x*2.1,h*2.4-age*2.));
	float mist = noise2(vec2(x*4.0+warp*1.8,h*1.9-age*3.1));
	float rays = noise2(vec2(x*10.+warp*2.5,h*2.5-age*4.4));
	float gust = noise2(vec2(x*22.+4.*warp+2.*mist,h*5.-age*6.));
	float haze = noise2(vec2(x*6.-h*3.+rays*0.4,h*4.-age*2.));
	float curtain = smoothstep(-0.016,0.13,h)*(1.-smoothstep(0.54,1.03,h+(0.5-mist)*0.36));
	float edge = 1.-smoothstep(0.63,1.01,abs(x)+0.22*(0.5-warp));
	float stripes = (0.06+mist*mist*0.62+rays*rays*0.26+0.26*gust*gust+0.42*haze*haze)*curtain*edge;
	float white = smoothstep(0.46,0.88,mist*0.58+warp*0.25+rays*0.35)*curtain;
	float line = bloom(h*116.)*(1.-smoothstep(0.84,1.,abs(x)));
	float root = bloom(h*14.)*edge;
	vec3 c = mix(vec3(0.16,0.49,0.96),vec3(0.90,1.,1.),clamp(0.19+white*0.65+mist*0.35+0.21*gust,0.,1.));
	c = mix(c,vec3(0.24,0.37,1.),clamp(line+root*0.6,0.,1.));
	float a = stripes*(0.77+white*0.24)+line*0.84+root*(0.23+0.36*warp);
	return vec4(c,min(a,0.95)*(1.-release)*(1.-smoothstep(0.92,1.,abs(p.y))));
}

void fragment() {
	vec2 p = UV*2.-1.;
	vec4 layer;
	if (kind == 0) {
		layer = guard(p);
	} else if (kind == 1) {
		layer = charged(p);
	} else if (kind == 2) {
		layer = cyclone(p);
	} else {
		layer = barrier(p);
	}
	COLOR = vec4(layer.rgb,layer.a*COLOR.a);
}
