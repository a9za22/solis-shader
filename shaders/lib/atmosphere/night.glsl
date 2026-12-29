#ifndef SOLIS_NIGHT_GLSL
#define SOLIS_NIGHT_GLSL

// Bound by Iris from the world clock. No camera, client uptime or moon-phase
// dependency in the night selection. Use different bits for orientation.
uniform int worldDay;
uniform int worldTime;

uint skyMix(uint x) {
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    return x ^ (x >> 16u);
}
float skyUnit(uint x) { return float(x >> 8u) * (1.0 / 16777216.0); }

bool isAuroraNight(uint seed) {
    #if NIGHT_SKY == 1
        return false;
    #elif NIGHT_SKY == 2
        return true;
    #else
        return (seed & 1u) != 0u;
    #endif
}

// All pixels of a fullscreen draw share one sidereal frame and meteor.
// Only the deferred sky has this vertex path. Other passes use the same
// equations directly (no extra vertex work for translucent geometry).
#if defined(AMBER_SKY_VERTEX) || defined(AMBER_SKY_FRAGMENT)
    #ifdef AMBER_SKY_VERTEX
        #define NIGHT_IO out
    #else
        #define NIGHT_IO in
    #endif
    flat NIGHT_IO uint skyKey;
    flat NIGHT_IO vec4 spinAndTint;
    flat NIGHT_IO vec4 poleAndFold;
    flat NIGHT_IO vec4 meteorOrigin;
    flat NIGHT_IO vec3 meteorHead;
    flat NIGHT_IO vec3 meteorAlong;
    flat NIGHT_IO vec3 meteorNormal;
    #undef NIGHT_IO
#endif

#ifndef AMBER_SKY_FRAGMENT
void meteorFrame(uint seed, float seconds, out vec4 base, out vec3 pointNow, out vec3 forwardDir, out vec3 plane) {
    base = vec4(0.);
    pointNow = forwardDir = plane = vec3(0.);
    #if METEORS > 0
        float slot = METEORS == 2 ? 7.5 : 15.0;
        uint eventSeed = seed + uint(floor(seconds / slot)) * 11u + 901u;
        float t = mod(seconds,slot) - (0.08 + 0.72*skyUnit(skyMix(eventSeed))) * slot;
        if (t < 0.0 || t > 1.32) return;
        float phi = TAU * skyUnit(skyMix(eventSeed + 1u)) - 2.46;
        float altitude = 0.66 + 0.55 * skyUnit(skyMix(eventSeed + 2u));
        vec3 horizon = vec3(-sin(phi),0.0,cos(phi));
        vec3 origin = horizon*cos(altitude) + vec3(0.,sin(altitude),0.);
        vec3 lateral = vec3(cos(phi),0.,sin(phi));
        float handed = skyUnit(skyMix(eventSeed + 3u)) < .5 ? -1.0 : 1.0;
        float angle = .42 + .55*skyUnit(skyMix(eventSeed + 4u));
        vec3 tangent = lateral*(handed*cos(angle)) + cross(origin,lateral)*(-sin(angle));
        float pos = t*.57;
        vec3 head = origin*cos(pos) + tangent*sin(pos);
        vec3 along = tangent*cos(pos) - origin*sin(pos);
        base = vec4(origin,t);
        pointNow = head;
        forwardDir = along;
        plane = cross(origin,tangent);
    #endif
}
#endif

#ifdef AMBER_SKY_VERTEX
void initNight(float seconds) {
    uint seed = skyMix(uint(worldDay)+1u);
    skyKey = seed;
    float angle = (skyUnit(seed)-.41)*TAU + (float(worldTime)-18000.)*.000045;
    float v = skyUnit(skyMix(seed+7u));
    spinAndTint = vec4(cos(angle),sin(angle),v,skyUnit(skyMix(seed+4u)));
    poleAndFold = vec4(normalize(vec3(.35,.34+.27*v,-.82)),skyUnit(skyMix(seed+21u)));
    meteorFrame(seed,seconds,meteorOrigin,meteorHead,meteorAlong,meteorNormal);
}
#else
vec3 shootingStar(vec3 d, uint seed, float seconds) {
    #if METEORS == 0
        return vec3(0.);
    #else
        #ifdef AMBER_SKY_FRAGMENT
            vec4 base = meteorOrigin;
            vec3 head = meteorHead, along = meteorAlong, plane = meteorNormal;
        #else
            vec4 base;
            vec3 head, along, plane;
            meteorFrame(seed,seconds,base,head,along,plane);
        #endif
        float t = base.w;
        if (t <= 0. || dot(base.xyz,d) < .68) return vec3(0.);
        float pos = t*.57;
        float back = -dot(d,along);
        if (back < -.018 || back > .245) return vec3(0.);
        float across = dot(d,plane);
        float width = mix(1200.,2100.,smoothstep(0.,.22,back));
        float trail = exp2(-max(back,0.)*19.) * smoothstep(-.001, .003, back)
                    * (1.-smoothstep(.16,.24,back)) * (1.-smoothstep(pos, pos+.009, back));
        float r2 = dot(d-head,d-head);
        vec3 light = vec3(1.0,.91,.72) * (exp2(-r2*470000.)*4.0 + exp2(-r2*24000.)*.23);
        light += mix(vec3(1.,.91,.7),vec3(.28,.57,1.),smoothstep(.0,.105,back))
               * (1.8*exp2(-pow2(across*width))+.17*exp2(-pow2(across*302.))) * trail;
        return light * smoothstep(0.,.115,t) * (1.-smoothstep(.72,1.32,t));
    #endif
}

// B/A store the square-root intensities of separate green and violet curtains.
// Oscillations are periodic around the azimuth, including the atan seam.
vec3 polarCurtain(vec3 d, uint seed, float seconds) {
    float az = dot(d.xz,d.xz)>1.e-8 ? atan(d.z,d.x) : 0.;
    float phase = skyUnit(seed)*TAU;
    float x = az+phase;
    float t = seconds*.14;
    float sway = sin(x*3.+t) + .45*sin(x*7.-1.6*t);
    float h = d.y + .030*sway + .041*sin(x*2.+phase) + .009*sin(x*14.+t);
    float a = x + .105*(d.y-.4)*sin(x*4.+t*.7) + .016*sin(d.y*7.+x*3.-t) + .043*sin(t*.63+x*2.) + .013*sin(x*6.+t*.94);
    vec2 c = textureLod(colortex9,vec2(a/TAU+.5,clamp(h,.001,.999)),0.).ba;
    vec2 v = textureLod(colortex9,vec2((a+.13+.036*sin(t+x*4.))/TAU+.5,
                         clamp(h*.87+.015*sin(t+x*5.),.001,.999)),0.).ba;
    c = c*c + v*v*.24;
    #ifdef AMBER_SKY_FRAGMENT
        float hue = spinAndTint.w;
    #else
        float hue = skyUnit(skyMix(seed + 4u));
    #endif
    vec3 green = mix(vec3(.042,.90,.39),vec3(.04,.87,.84),hue);
    vec3 violet = mix(vec3(.56,.105,.62),vec3(.39,.14,.88),hue);
    float flutter = .88 + .12*sin(x*17.+t*1.9+3.0*sway);
    return (green*c.x*.73 + violet*c.y*.42) * flutter
         * smoothstep(.035,.19,d.y) * (1.-smoothstep(.875,.998,d.y));
}

vec3 galacticBand(vec3 dir, uint seed, inout float star) {
    #ifdef AMBER_SKY_FRAGMENT
        float variation=spinAndTint.z, fold=poleAndFold.w;
        vec3 pole=poleAndFold.xyz;
    #else
        float variation=skyUnit(skyMix(seed+7u)), fold=skyUnit(skyMix(seed+21u));
        vec3 pole=normalize(vec3(.35,.34+.27*variation,-.82));
    #endif
    float z=dot(dir,pole);
    if (abs(z)>.695) return vec3(0.);
    vec3 side=normalize(cross(pole,vec3(0,1,0)));
    vec3 apex=cross(side,pole);
    float lat=asin(clamp(z,-1.,1.));
    float lon=atan(dot(dir,apex),dot(dir,side));
    float heading=lon + 2.52 + .98*(variation-.5);
    lat += .034*(fold-.5)*sin(5.*heading+fold*TAU);
    if ((seed & 8u) != 0u) heading = -heading;
    vec2 uv=vec2(heading/TAU,lat/1.6)+.5;
    vec2 cloud=textureLod(colortex9,uv,0.).rg;
    float density=cloud.x*cloud.x;
    float warm=smoothstep(.18,.78,cloud.y);
    float rose=smoothstep(.50,.90,cloud.y)*(.34+.27*fold);
    vec3 cool=mix(vec3(.29,.54,1.),vec3(.56,.47,.97),variation);
    vec3 palette=mix(cool,vec3(1.,.87,.79),warm);
    palette=mix(palette,vec3(1.,.49,.72),rose);
    // A second, sparse population of fine star clusters follows the dust.
    float band=exp2(-pow2(lat*5.2));
    vec3 grid=dir*282.;
    vec3 id=floor(grid);
    vec3 jitter=hash33(id);
    vec3 delta=fract(grid)-.5-(jitter-.5)*.56;
    float pin=exp2(-dot(delta,delta)*79.)*smoothstep(.29,.95,fract(jitter.y*13.59));
    pin*=(.12*band+2.36*density);
    star*=1.+band;
    return (palette*density*1.06 + vec3(.72,.85,1.)*pin*1.33) * (1.-smoothstep(.52,.69,abs(z)));
}
#endif
#endif
