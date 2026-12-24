// Traducción de los dos sombreadores de cielo.js. Primero la foto (flujo y revelado) en una textura intermedia;
// después, a tamaño real, sol, luna, estrellas, agua, nieve, filtro degradado y grano.
// Las coordenadas uv van como en el original, con el cero abajo: las fotos se suben ya volteadas.
#include <metal_stdlib>
using namespace metal;

struct SkyVertex { float4 pos [[position]]; float2 uv; };

// Todo en float4 para que la disposición coincida con el [SIMD4<Float>] que arma Swift.
struct PhotoUniforms {
    float4 peso, desX, esp, arb;
    float4 gArr[4]; float4 gAba[4]; float4 gRev[4];
    float4 cam;      // escala, horizonte
    float4 tam;      // aspecto.x, aspecto.y, res.x, res.y
    float4 tv;       // t, viento.x, viento.y, fino
    float4 luzPos, luzCol, bruma, rayo;
    float4 extra;    // cortina, bancos
};

struct FinishUniforms {
    float4 tam;      // aspecto.x, aspecto.y, res.x, res.y
    float4 cam;      // t, escala, horizonte, disco
    float4 sol;      // x, y, radio, lunaR
    float4 solCol, halo, luna, filtro;
    float4 cielo;    // lunaD, estrellas, ciudad, lluvia
    float4 caida;    // nieve, inclina, grano
};

vertex SkyVertex skyVertex(uint id [[vertex_id]]) {
    float2 p = float2(float((id << 1) & 2), float(id & 2));
    SkyVertex v; v.uv = p; v.pos = float4(p * 2. - 1., 0., 1.);
    return v;
}

// Como en WebGL, también cuando el primer borde es mayor que el segundo.
static inline float ss(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3. - 2. * t); }
static inline float h11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
static inline float h21(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static inline float3 h23(float2 p) { float3 q = fract(float3(p.xyx) * float3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
static inline float ruido(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h21(i), h21(i + float2(1, 0)), f.x), mix(h21(i + float2(0, 1)), h21(i + float2(1, 1)), f.x), f.y); }
static inline float fbm(float2 p) { float s = 0., a = .5; for (int i = 0; i < 4; i++) { s += a * ruido(p); p = float2x2(float2(1.6, 1.2), float2(-1.2, 1.6)) * p + 7.3; a *= .5; } return s; }
static inline float3 lin(float3 c) { return c * c * (c * .305 + .682) + c * .0125; }

constexpr sampler fotoSampler(address::mirrored_repeat, filter::linear, mip_filter::linear);
constexpr sampler cieloSampler(address::clamp_to_edge, filter::linear);

// Con gradiente explícito: el salto de fase del flujo dejaría una línea si la GPU eligiera el nivel sola.
static inline float3 foto(array<texture2d<float>, 4> f, int i, float2 q, float2 gx, float2 gy) {
    return f[i].sample(fotoSampler, q, gradient2d(gx, gy)).rgb;
}

fragment float4 skyPhotos(SkyVertex in [[stage_in]], constant PhotoUniforms &u [[buffer(0)]], array<texture2d<float>, 4> f [[texture(0)]]) {
    float2 uv = in.uv, aspecto = u.tam.xy, res = u.tam.zw, cam = u.cam.xy, viento = u.tv.yz;
    float t = u.tv.x, fino = u.tv.w, cortina = u.extra.x, bancos = u.extra.y;
    float4 luzPos = u.luzPos, bruma = u.bruma, rayo = u.rayo; float3 luzCol = u.luzCol.rgb;
    float2 px = float2(uv.x * aspecto.x, uv.y);                       // unidades: alto de la ventana
    float2 P = float2(px.x - aspecto.x * .5, uv.y - cam.y) / cam.x;   // tangentes
    float y = max(P.y, 0.);
    // techo de nubes plano: arriba corre, en el horizonte casi nada
    float2 vel = float2(viento.x * (y + .03), 0.) + viento.y * float2(P.x * y, y * y);
    float T = 21., fase = t / T + .3 * ruido(P * 1.3 + 3.);
    float a = fract(fase), b = fract(fase + .5);
    float2 hervor = (float2(ruido(P * 7. + float2(t * .05, 0.)), ruido(P * 7. + float2(9., t * .045))) - .5) * .010 * min(y * 3., 1.);
    float2 Pa = P - (a - .5) * T * vel + hervor, Pb = P - (b - .5) * T * vel + hervor.yx;
    float w = ss(.22, .78, 1. - abs(2. * a - 1.));
    float3 L = float3(0.), Lh = float3(0.); float nube = 0.; float2 sil = float2(0.);
    float2 paso = float2(aspecto.x, 1.) / (res * cam.x);
    float h = clamp(P.y / .75, 0., 1.);
    float2 hoj = float2(0.); if (bancos > .01 && P.y > -.05 && P.y < .35) hoj = float2(fbm(P * 64.), fbm(P * 38. + 9.)) - .47;
    for (int i = 0; i < 4; i++) {
        if (u.peso[i] < .002) continue;
        float2 e = float2(u.esp[i] / 1.534, 1. / 1.14), o = float2(.5 + u.esp[i] * u.desX[i], .22 / 1.14);
        float2 qa = Pa * e + o, qb = Pb * e + o;
        float2 gx = float2(paso.x, 0.) * e, gy = float2(0., paso.y) * e;
        float3 ca = foto(f, i, qa, gx * .7, gy * .7), cb = foto(f, i, qb, gx * .7, gy * .7);
        // la fase con más nube manda en el cruce: así cambia de forma en vez de transparentarse
        float la = dot(ca, float3(.4, .5, .1)), lb = dot(cb, float3(.4, .5, .1)), k = u.gRev[i].w;
        float wa = w * exp(k * (la - lb)), wb = (1. - w) * exp(k * (lb - la)), m = wa / max(wa + wb, 1e-4);
        float3 c = mix(cb, ca, m);
        if (fino < .5 || bancos > .01) {                                // enfoque de revelado; las nubes de nieve son lisas y no lo piden
            float3 d = mix(foto(f, i, qb, gx * 4.6, gy * 4.6), foto(f, i, qa, gx * 4.6, gy * 4.6), m);
            c = max(c + (c - d) * .35, 0.);
        }
        if (bancos > .01) c = mix(c, mix(foto(f, i, qb, float2(.03, 0.), float2(0., .022)), foto(f, i, qa, float2(.03, 0.), float2(0., .022)), m), bancos * ss(.10 + .13 * (1. - u.arb[i]), .19 + .13 * (1. - u.arb[i]), P.y));
        float azul = (c.b - c.r) / max(c.b, .02);
        float nb = 1. - ss(u.gRev[i].z, u.gRev[i].z + .22, azul);
        c = lin(c); float g = dot(c, float3(.2126, .7152, .0722));
        c = mix(float3(g), c, u.gRev[i].y);
        c *= pow(max(g, 1e-4) / .22, u.gRev[i].x - 1.);
        c *= mix(u.gAba[i].rgb, u.gArr[i].rgb, ss(0., 1., h));
        L += u.peso[i] * c; nube += u.peso[i] * nb;
        // siluetas: los árboles de la propia foto, repetidos a otras dos distancias
        if (bancos * u.arb[i] > .01) for (int n = 0; n < 2; n++) {
            float es = n == 0 ? .74 : .46; float2 B = float2(P.x * es + (n == 0 ? .30 : -.43), P.y * es + (n == 0 ? -.010 : .012));
            if (B.y > (n == 0 ? .23 : .17) || P.y < -.05) continue;
            float ls = dot(foto(f, i, float2(B.x, .165) * e + float2(.5, o.y), float2(.03, 0.), float2(0., .03)), float3(.3, .6, .1));
            float lb2 = dot(foto(f, i, B * e + float2(.5, o.y), float2(.006, 0.), float2(0., .006)), float3(.3, .6, .1));
            float re = (ls - lb2) / max(ls, .02);
            float ma = ss(.085, n == 0 ? .17 : .135, re + ss(.028, .085, re) * (n == 0 ? hoj.x : hoj.y) * (n == 0 ? .10 : .12) * ss(.6, 1., u.arb[i]))
                * ss(-.05, .06, P.y) * ss(n == 0 ? .23 : .17, n == 0 ? .17 : .13, B.y) * min(1., u.arb[i] * 1.7);
            if (n == 0) sil.x += u.peso[i] * ma; else sil.y += u.peso[i] * ma;
        }
        // color de la bruma: el de la propia foto junto al horizonte, muy desenfocado
        float3 z = lin(foto(f, i, float2(P.x * e.x + o.x, (.22 + .03) / 1.14), float2(.05, 0.), float2(0., .05))); float gz = dot(z, float3(.2126, .7152, .0722));
        Lh += u.peso[i] * mix(float3(gz), z, u.gRev[i].y) * pow(max(gz, 1e-4) / .22, u.gRev[i].x - 1.) * u.gAba[i].rgb;
    }
    // luz del astro sobre las nubes, concentrada donde está
    float2 dl = px - luzPos.xy; float r = length(dl * float2(1., 1.15));
    float cerca = exp(-r * r / (luzPos.z * luzPos.z)), lejos = 1. / (1. + pow(r / luzPos.z, 2.) * 2.);
    L *= 1. + luzCol * luzPos.w * (cerca * .75 + lejos * .35);
    // cortinas de agua a lo lejos
    if (cortina > .01) {
        float x = P.x * 2.2 + P.y * .55 * sign(viento.x + .001) - t * .006;
        float cc = ss(.34, .62, fbm(float2(x * 1.7, P.y * .35 + 2.))) * (.72 + .28 * ruido(float2(x * 26., P.y * 1.2)));
        float v = ss(.55, .12, P.y) * ss(-.06, .05, P.y);
        L = mix(L, L * .40 + bruma.rgb * .12, cc * v * cortina * 1.);
    }
    // relámpago por dentro
    if (rayo.z > .001) {
        float2 dr = (px - rayo.xy) * float2(.8, 1.25); float lum = dot(L, float3(.3, .6, .1));
        dr += (float2(fbm(px * 3. + rayo.w), fbm(px * 3. + 40. + rayo.w)) - .47) * .30; float gg = exp(-dot(dr, dr) / .030) * .85 + exp(-dot(dr, dr) / .16) * .30;
        L += float3(.78, .84, 1.) * rayo.z * gg * (.02 + 4.2 * lum * sqrt(lum * 5.)) * ss(-.02, .12, P.y);
    }
    // bruma del horizonte: tapa la línea y lo que hay debajo
    float yb = P.y + .018 * (ruido(float2(P.x * 3. + t * .004, 1.)) - .5);
    float bh = .80 * exp(-max(yb, 0.) / max(bruma.w, .01)) + .16 * exp(-max(yb, 0.) / (bruma.w * 4.));
    bh = mix(bh, .93, ss(.02, -.10, yb));
    float3 hor = mix(bruma.rgb, Lh, .62) * (1. + luzCol * luzPos.w * .5 * exp(-pow((px.x - luzPos.x) / .42, 2.)));
    hor *= mix(1., .72, ss(.0, -.20, P.y));
    L = mix(L, hor, bh);
    // bancos de niebla a tres distancias
    if (bancos > .01) {
        float3 sombra = bruma.rgb * float3(.50, .54, .60); L = mix(L, bruma.rgb * .92, ss(.03, -.14, P.y) * .7 * bancos);
        float hondo = fbm(float2(px.x * 1.5 - t * .010, uv.y * 2.6 + t * .004));
        L *= 1. + (hondo - .47) * .42 * bancos;
        L = mix(L, sombra * 1.28, sil.x * .46 * bancos);
        for (int n = 0; n < 3; n++) {
            float fk = float(n), es = 1.5 + fk * 1.1, vv = .014 + .012 * fk;
            float2 q = float2(px.x * es * .62 - t * vv * (1. + fk * .4) + fk * 13., (uv.y + .02 * fk) * es * 3.0 + fk * 5. + .12 * sin(t * .05 + fk));
            q += .55 * (float2(ruido(q * 1.7 + t * .03), ruido(q * 1.7 + 9. - t * .025)) - .5);
            float cap = ss(.34, .74, fbm(q)) * exp(-pow((P.y - (.05 + .17 * fk)) / (.13 + .13 * fk), 2.));
            L = mix(L, bruma.rgb * (1.20 - .05 * fk), cap * bancos * (.74 - .10 * fk));
            if (n == 0) L = mix(L, sombra, sil.y * .84 * bancos * (1. - .62 * cap));
            nube = max(nube, sil.y * (1. - .5 * cap));
        }
    }
    float4 sale = float4(sqrt(max(L, 0.) * .25), nube);                 // raíz: menos bandas en 8 bits
    if (fino > .01) {                                                   // y en los cielos lisos, tramado
        float2 gp = float2(in.pos.x, res.y - in.pos.y) + floor(fmod(t * 12., 97.)) * 3.7;
        sale.rgb += (h23(gp) + h23(gp + 71.3) - 1.) * fino / 255.;
    }
    return sale;
}

static float capaLluvia(float2 p, float cw, float largo, float vel, float ancho, float dens, float s, float t, float inclina) {
    p.x += p.y * inclina * (.8 + .5 * s * .1); float c = floor(p.x / cw); float r = h11(c * 1.37 + s * 71.);
    float yy = p.y + t * vel * (.8 + .4 * r) + r * 17.; float paso = largo * (2.2 + 2.5 * r); float fl = floor(yy / paso);
    float3 q = h23(float2(c + s * 31., fl)); if (q.x > dens) return 0.;
    float dx = (fract(p.x / cw) - .5 - (q.y - .5) * .7) * cw, u = fract(yy / paso) * paso / (largo * (.55 + .8 * q.z));
    float an = ancho * (.6 + .8 * q.y);
    return exp(-dx * dx / (an * an)) * ss(0., .25, u) * ss(1., .55, u) * (.35 + .9 * q.z * q.z);
}

// Un copo por celda, con la rejilla girada y agrupados por rachas. Sale (cuánto tapa, tono).
static float2 copos(float2 p, float c, float rad, float bl, float vel, float dens, float s, float t, float inclina) {
    float ra = .3 * sin(p.y / (c * 4.1) + t * .31 + s * 7.) + .2 * sin(p.y / (c * 2.3) - t * .23 + s * 3.);
    p.y += t * vel; p.x += inclina * p.y * (.55 + .9 * h11(s * 3.3)) + ra * c * .9;
    float gi = .5 * sin(s * 5.1); p = float2x2(float2(cos(gi), sin(gi)), float2(-sin(gi), cos(gi))) * p;
    float2 i = floor(p / c), f = fract(p / c) - .5; float3 q = h23(i + s * 47.);
    if (q.z > dens * 1.85 || q.z > dens * (.15 + 1.7 * ruido(i * .23 + s * 11.))) return float2(0.);
    float3 k = h23(i * 1.3 + s * 19. + 7.); float ro = rad * (.42 + 1.15 * k.x * k.x * k.x + .25 * k.y); float2 m = float2(max(.40 - ro * (1. + bl) / c, 0.));
    float2 o = (q.xy * 2. - 1.) * m + float2(sin(t * (.6 + k.x) + q.y * 6.28), .6 * cos(t * (.8 + k.y) + q.x * 6.28)) * .09;
    float2 d = float2x2(float2(cos(gi), -sin(gi)), float2(sin(gi), cos(gi))) * ((f - o) * c);
    float va = -inclina * (.55 + .9 * h11(s * 3.3)); float2 ej = float2(va, 1.) / sqrt(1. + va * va);
    d = float2(dot(d, float2(ej.y, -ej.x)), dot(d, ej) / (1.08 + .4 * k.z)); // estela del obturador
    float fu = ro * (1. + .20 * (1. - bl)) * (1. + bl); if (dot(d, d) > fu * fu) return float2(0.);
    ro *= 1. + .20 * (1. - bl) * sin(atan2(d.y, d.x) * 3. + q.x * 20.);
    return float2(ss(ro * (1. + bl), ro * (1. - bl), length(d)) * (.45 + .55 * k.y), k.z);
}

// Terreno de la luna: ondulado y con cráteres de dos tamaños.
static float crater(float2 p) { float2 i = floor(p); float3 q = h23(i + 5.); float r = .10 + .24 * q.z * q.z, d = length(fract(p) - .5 - (q.xy - .5) * .36) / r; return (.32 * exp(-(d - 1.) * (d - 1.) * 9.) - (1. - ss(.3, 1., d))) * r; }
static float suelo(float2 p) { return ruido(p * 3.5 + 2.) * .16 + ruido(p * 8.) * .05 + crater(p * 3.1 + 7.) * .17 + crater(p * 6.7) * .10; }

// La textura intermedia tiene la primera fila arriba; uv tiene el cero abajo.
static inline float4 leeCielo(texture2d<float> c, float2 uv) { return c.sample(cieloSampler, float2(uv.x, 1. - uv.y), level(0.)); }

fragment float4 skyFinish(SkyVertex in [[stage_in]], constant FinishUniforms &u [[buffer(0)]], texture2d<float> cielo [[texture(0)]]) {
    float2 uv = in.uv, aspecto = u.tam.xy, res = u.tam.zw;
    float t = u.cam.x, escala = u.cam.y, hz = u.cam.z, disco = u.cam.w;
    float3 sol = u.sol.xyz; float lunaR = u.sol.w;
    float4 solCol = u.solCol, halo = u.halo, luna = u.luna, filtro = u.filtro;
    float lunaD = u.cielo.x, estrellas = u.cielo.y, ciudad = u.cielo.z, lluvia = u.cielo.w;
    float nieve = u.caida.x, inclina = u.caida.y, grano = u.caida.z;

    float2 px = float2(uv.x * aspecto.x, uv.y); float4 s = leeCielo(cielo, uv); float3 L = s.rgb * s.rgb * 4.; float claro = 1. - s.a;
    float Y = (uv.y - hz) / escala;
    // estrellas: brillo con ley de potencias, color por temperatura
    if (estrellas > .01) {
        float3 e = float3(0.);
        for (int k = 0; k < 3; k++) {
            float n = k == 0 ? 11. : k == 1 ? 34. : 92.; float2 g = px * n + float(k) * 31.7; float2 i = floor(g); float3 q = h23(i); float m = h21(i + 91.);
            if (m > (k == 0 ? .34 : k == 1 ? .5 : .55)) continue;
            float2 d = (fract(g) - .2 - .6 * q.xy) / n * 760.; float br = pow(q.z, k == 0 ? 5. : 7.) * (k == 0 ? 2.6 : k == 1 ? .9 : .34) + .012;
            float ra = .55 + .35 * min(br, 1.2); float ti = 1. + .22 * sin(t * (2. + 5. * q.x) + q.y * 40.) * (1. - ss(.1, .8, Y));
            float3 co = mix(float3(1., .74, .52), float3(.66, .79, 1.), ss(.15, .75, fract(q.x * 7.3 + m * 5.)));
            e += co * br * ti * (exp(-dot(d, d) / (ra * ra)) + .03 * exp(-dot(d, d) / (ra * ra * 14.)));
        }
        float ml = length(px - luna.xy);
        L += e * estrellas * claro * ss(lunaR * .95, lunaR * 1.1, ml + 1. - step(.01, luna.w)) * ss(.02, .45, Y) * (1. - .75 * luna.w * exp(-ml * ml / .05));
    }
    // sol
    float2 ds = px - sol.xy; float r = length(ds);
    float2 cs = float2(sol.x / aspecto.x, sol.y); float ts = 0.;
    for (int k = 0; k < 6; k++) { float a = float(k) * 1.0472; ts += 1. - leeCielo(cielo, cs + float2(cos(a) / aspecto.x, sin(a)) * (k % 2 == 0 ? .012 : .03)).a; }
    float tapa = mix(1., mix(ts / 6., claro, .3), .97), ang = atan2(ds.y, ds.x);
    // de día la cámara no ve un disco: ve un destello que se apaga poco a poco. Con niebla o en el horizonte, sí
    tapa *= mix(1., claro, ss(.6, 1., disco));
    float puas = 1. + .30 * pow(abs(cos(ang * 3. + .35)), 10.) * ss(.01, .06, r) + .10 * sin(ang * 11. + 2.) * ss(.01, .04, r);
    float nucleo = mix(puas / (1. + pow(r / (sol.z * .62), 2.7)), (1. - ss(sol.z * .66, sol.z * 1.22, r)) * .30 + .10 * exp(-r / .045) + .05 * exp(-r / .13), disco);
    L += solCol.rgb * solCol.w * nucleo * tapa;
    float brillo = .95 * exp(-r / .030) + .36 * exp(-r / .085) + .13 * exp(-r / .30);
    L += halo.rgb * halo.w * brillo * mix(tapa, 1., ss(.0, .16, r) * .55 + .1) * (1. + .10 * sin(ang * 7. + 1.) * exp(-r / .1));
    // luna: solo se pinta lo que tiene luz; donde no la hay queda el cielo de detrás, con su resplandor
    if (luna.w > .01) {
        float2 d = (px - luna.xy) / lunaR; float rr = length(d), an = luna.z * 6.2832; float3 l = normalize(float3(sin(an), .12, -cos(an))); float parte = .5 - .5 * cos(an), vela = 1. - ss(.12, .55, luna.w);
        // el resplandor sale de la parte con luz y pasa por delante de todo el disco, sin recortarlo
        float rg = length(d - l.xy * (1. - parte) * .8); L += float3(.62, .72, .95) * luna.w * (.35 + .65 * sqrt(parte)) * (.055 * exp(-sqrt(rg * rg + .5) / 1.9) + .022 / (1. + rg * rg * .02)) * mix(1.6, 1., claro);
        if (lunaD < .99) L *= 1. + float3(.90, 1., 1.16) * luna.w * (1. - lunaD) * (1.9 * exp(-rr * rr / 14.) + 2.2 * exp(-rr / 6.)); // la nube encendida por detrás
        if (rr < 1.08 && lunaD > .01) {
            float z = sqrt(max(0., 1. - rr * rr)); float2 md = float2x2(float2(.86, .5), float2(-.5, .86)) * d;
            float ma = ss(.33, .70, fbm(md * 1.5 + 4.7 + .5 * float2(ruido(md * 3.), ruido(md * 3. + 20.)))), cr = fbm(md * 7. + 2.);
            // relieve: pendientes del terreno, que solo se notan donde la luz llega rasante
            float2 pe = float2(suelo(md + float2(.03, 0.)), suelo(md + float2(0., .03))) - suelo(md);
            float3 no = normalize(float3(d, z) - float3((pe * float2x2(float2(.86, .5), float2(-.5, .86))) * 3.2 * (1. - .45 * ma) * (1. - vela), 0.));
            float m0 = dot(no, l), lu = ss(-.02, .80, m0); lu *= mix(.35 + .65 * lu, 1., parte * parte * parte);
            float al = mix(mix(1., .40, ma) * (.78 + .40 * cr), .8, vela * .8), borde = 1. - ss(.95 - .60 * vela, 1.03, rr), ve = lunaD * borde * mix(clamp(luna.w * 1.3 - .6, 0., .7), 1., claro);
            L = max(L, L * (1. - .9 * ss(0., .35, lu) * ve) + float3(1., .96, .88) * al * lu * luna.w * 1.08 * ve); // nunca más oscura que el cielo
            L += float3(.55, .68, 1.) * .0016 * luna.w * (1. - ss(.04, .20, parte)) * (1. - .5 * ma) * (1. - ss(.0, .25, lu)) * ve;
        }
    }
    L += float3(1., .56, .26) * ciudad * exp(-abs(Y - .005) / (Y > 0. ? .085 : .045)) * (.35 + 1.1 * ruido(float2(px.x * 2.3, 3.))) * .05;
    float2 q = float2(px.x, uv.y) * 760.;
    if (lluvia > .01) {
        float3 am = pow(leeCielo(cielo, float2(uv.x, mix(uv.y, .62, .5))).rgb, float3(2.)) * 4.; float ra = .7 + .6 * ruido(float2(px.x * 1.7 + t * .25, uv.y * 1.3 + t * .5));
        float a = 0.; a += capaLluvia(q, 3.1, 13., 620., .42, .50, 1., t, inclina) * .20; a += capaLluvia(q, 5.3, 22., 800., .55, .42, 2., t, inclina) * .26; a += capaLluvia(q, 11., 42., 1050., .75, .34, 3., t, inclina) * .30;
        a += capaLluvia(q, 29., 88., 1400., 1.25, .26, 4., t, inclina) * .26; a += capaLluvia(q, 83., 190., 1900., 3.4, .20, 5., t, inclina) * .13;
        float3 ga = max(L, am * .9) * 1.5 + .035 * sqrt(am + .002); L = mix(L, ga, clamp(a * ra * lluvia * 1.5, 0., .75));
    }
    if (nieve > .01) {
        float3 am = float3(0.);
        for (int k = 0; k < 4; k++) { float x = (float(k) + .5) / 4.; float3 a = leeCielo(cielo, float2(x, k % 2 == 0 ? .55 : .72)).rgb; am += a * a * 4. * mix(1. - x, x, uv.x) * .5; }
        float al = dot(am, float3(.2126, .7152, .0722)), dia = ss(.10, .34, al);
        // cortinas de nieve lejana: aire lleno, sin copos sueltos
        float hi = ruido(float2(px.x * 7. + uv.y * inclina * 9. + t * .04, uv.y * 2.2 + t * .20)), ve = ruido(float2(px.x * 2.1 + uv.y * inclina * 2. + t * .015, uv.y * .9 + t * .05)) * .72 + hi * .28;
        L = mix(L, am * (.98 + .14 * hi), ss(.28, .72, ve) * .60 * nieve);
        float3 deNoche = am * .9 + float3(.95, .98, 1.04) * (dot(am, float3(.5)) + .02) * 1.25; float3 fo = L; float lf = dot(L, float3(.2126, .7152, .0722)), ma = .35 + 1.2 * ruido(float2(px.x * 1.9 + t * .1, uv.y * 1.6 + t * .12));
        for (int k = 0; k < 7; k++) {
            float2 a; float op;
            if (k == 0) { a = copos(q, 6.5, .85, .95, 26., .42, 1., t, inclina); op = .30 * ma * (1. - .45 * dia); }
            else if (k == 1) { a = copos(q, 11., 1.25, .9, 38., .40, 2., t, inclina); op = .46 * ma * (1. - .35 * dia); }
            else if (k == 2) { a = copos(q, 20., 2.0, .75, 58., .42, 3., t, inclina); op = .74 * ma; }
            else if (k == 3) { a = copos(q, 37., 3.2, .62, 88., .42, 4., t, inclina); op = .84; }
            else if (k == 4) { a = copos(q, 68., 5.6, .72, 132., .40, 5., t, inclina); op = .70; }
            else if (k == 5) { a = copos(q, 130., 12., .88, 200., .42, 6., t, inclina); op = .46; }
            else { a = copos(q, 250., 30., .95, 300., .45, 7., t, inclina); op = .30; }
            if (a.x < .004) continue;
            // a contraluz el copo es gris; delante de lo oscuro, blanco
            float gris = ss(.25, .95, ss(.50, .92, lf) + (a.y - .5) * .8);
            float3 deDia = mix(max(fo, am) * 1.5 + .22, fo * float3(.66, .70, .75), gris);
            L = mix(L, mix(deNoche, deDia, dia), clamp(a.x * op * nieve, 0., .94));
        }
    }
    // filtro degradado de fotógrafo: baja la exposición donde va el texto, con caída muy larga
    float2 fd = (uv - filtro.xy) / float2(.52, .44); float fq = dot(fd, fd); L *= mix(1., filtro.z, exp(-fq * fq * 1.1 - fq * .12));
    float2 vi = uv - .5; L *= 1. - .22 * dot(vi, vi) * 2.;
    // hombro suave en las luces
    float3 x = max(L - filtro.w, 0.); L = min(L, float3(filtro.w)) + (1. - filtro.w) * (1. - exp(-x / (1. - filtro.w)));
    float3 c = mix(L * 12.92, 1.055 * pow(max(L, 1e-5), float3(1. / 2.4)) - .055, step(float3(.0031308), L));
    float2 gp = floor(uv * res); float g1 = h21(gp + floor(fmod(t * 12., 97.)) * 13.7), g2 = h21(gp + floor(fmod(t * 12., 97.)) * 7.1 + 500.);
    c += (g1 + g2 - 1.) * (grano * (.5 + .5 * (1. - dot(c, float3(.33)))) + .004);
    return float4(c, 1.);
}
