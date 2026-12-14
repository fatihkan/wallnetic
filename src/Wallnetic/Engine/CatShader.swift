import Foundation
import simd

/// The cat as a signed distance field (#370, #371): one fragment shader
/// that finds, for every sample of a picture, where a ray from the camera
/// meets the cat, and lights and colours that point. Everything that moves
/// comes in as numbers from `CatModel`.
///
/// World: +x is the cat's forward, +y up, +z the cat's right side. Head
/// space: +x out of the face, +y up, +z the right ear; `q` is head space
/// with z folded, so one ear, eye and cheek stand for both.
enum CatShader {
    /// The values of `Cat` below, in its order: sixteen bytes each.
    static func values(for scene: CatModel.Scene, samples: Int, pieceX: Int, pieceY: Int) -> [SIMD4<Float>] {
        func wide(_ point: SIMD3<Float>, _ last: Float = 0) -> SIMD4<Float> { SIMD4(point.x, point.y, point.z, last) }
        // A colour as the shader lights it: linear, not sRGB.
        func colour(_ hex: UInt32) -> SIMD4<Float> {
            func channel(_ shift: UInt32) -> Float { pow(Float((hex >> shift) & 0xff) / 255, 2.2) }
            return SIMD4(channel(16), channel(8), channel(0), 1)
        }
        let cat = scene.figure, coat = scene.coat, head = cat.headAxes
        let part: Float = scene.part == .figure ? 1 : scene.part == .paws ? 2 : 0
        var values: [SIMD4<Float>] = [
            SIMD4(Float(scene.width * samples), Float(scene.height * samples),
                  Float(pieceX * samples), Float(pieceY * samples)),
            wide(scene.right), wide(scene.up), wide(scene.forward), wide(scene.center),
            SIMD4(scene.extent.x, scene.extent.y, scene.light, 0),
            wide(cat.hip), wide(cat.chest), SIMD4(cat.torsoR.x, cat.torsoR.y, 0, 0), wide(cat.belly), wide(cat.bellyR),
            SIMD4(cat.haunch, cat.neck, part, scene.eyesOnly ? 1 : 0),
        ]
        values += cat.legJ.map { wide($0) } + cat.legK.map { wide($0) } + cat.legF.map { wide($0) }
        values.append(wide(cat.legR))
        values += cat.tail.map { wide($0) }
        values += [wide(cat.tailR), wide(cat.headPos), wide(head.x), wide(head.y), wide(head.z),
                   SIMD4(cat.lid, cat.pupil, 0, 0), scene.gaze, cat.peekPaw,
                   colour(coat.fur), colour(coat.light), colour(coat.stripe), colour(coat.ear), colour(coat.iris),
                   colour(coat.irisRim), colour(coat.pupil), colour(coat.nose), colour(coat.line),
                   colour(coat.whisker), SIMD4(coat.stripes, coat.sheen, 0, 0)]
        return values
    }

    /// How many values `Cat` holds.
    static let valueCount = 52

    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Cat {
        // xy: the whole picture's size in samples. zw: where this piece of it starts.
        float4 picture;
        float4 camR; float4 camU; float4 camF;
        // The world point in the middle of the whole picture, and half of its size.
        float4 center;
        // z: how far to the viewer's left the light stands, 1 to 0.
        float4 extent;
        float4 hip; float4 chest; float4 torsoR; float4 belly; float4 bellyR;
        // x: the haunch's radius. y: how softly the head joins the body.
        // z: 0 the whole cat, 1 without the paws that hold an edge, 2 those paws alone.
        // w: 1 draws only the paint of the eyes.
        float4 build;
        float4 legJ[4]; float4 legK[4]; float4 legF[4];
        float4 legR;
        float4 tail[8];
        float4 tailR;
        float4 headPos; float4 hx; float4 hy; float4 hz;
        // x: how far the lids are closed. y: how wide the pupils are.
        float4 eyes;
        // xy: where the right eye looks. zw: the left eye.
        float4 gaze;
        float4 peekPaw;
        float4 fur; float4 light; float4 stripe; float4 ear; float4 iris; float4 irisRim; float4 pupil;
        float4 nose; float4 line; float4 whisker;
        // x: how strongly the stripes show. y: the sheen.
        float4 finish;
    };

    struct CatVertex {
        float4 position [[position]];
    };

    // One triangle that covers the viewport.
    vertex CatVertex catVertex(uint id [[vertex_id]]) {
        CatVertex out;
        out.position = float4(float((id << 1) & 2) * 2.0 - 1.0, float(id & 2) * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }

    constant float MAT_FUR = 1.0;
    constant float MAT_NOSE = 3.0;
    constant float MAT_WHISKER = 4.0;

    constant float3 SKULL_R = float3(0.225, 0.2, 0.25);
    constant float3 MUZZLE_C = float3(0.18, -0.085, 0.0);
    constant float3 NOSE_C = float3(0.249, -0.053, 0.0);
    constant float3 PAW_R = float3(0.066, 0.043, 0.054);
    constant float PAW_FORWARD = 0.022;

    // The eye is painted on the face: where its middle is (folded space), the
    // face's normal there, and the two directions across it.
    constant float3 EYE_P = float3(0.2, -0.012, 0.112);
    constant float3 EYE_N = float3(0.909, -0.069, 0.411);
    constant float3 EYE_H = float3(0.412, 0.0, -0.911);
    constant float3 EYE_V = float3(0.063, 0.997, 0.028);
    constant float2 EYE_SIZE = float2(0.056, 0.066);

    constant float3 EAR_B = float3(-0.015, 0.125, 0.14);
    constant float3 EAR_TIP = float3(-0.02, 0.205, 0.075);
    constant float EAR_FLAT = 0.36;
    constant float3 EAR_DISH_C = float3(0.05, 0.088, 0.03);
    constant float3 EAR_DISH_R = float3(0.036, 0.085, 0.05);

    // A union that rounds the crease between two shapes, k wide.
    float smin(float a, float b, float k) {
        float h = max(k - abs(a - b), 0.0) / k;
        return min(a, b) - h * h * k * 0.25;
    }
    float smax(float a, float b, float k) { return -smin(-a, -b, k); }

    float sdEllipsoid(float3 p, float3 r) {
        float k0 = length(p / r);
        float k1 = length(p / (r * r));
        return k0 * (k0 - 1.0) / max(k1, 1e-5);
    }

    // A capsule whose radius goes from ra at a to rb at b.
    float stick(float3 p, float3 a, float3 b, float ra, float rb) {
        float3 pa = p - a, ba = b - a;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
        return length(pa - ba * h) - mix(ra, rb, h);
    }

    float3 toHead(float3 p, constant Cat &u) {
        float3 d = p - u.headPos.xyz;
        return float3(dot(d, u.hx.xyz), dot(d, u.hy.xyz), dot(d, u.hz.xyz));
    }

    // The ear's own space: x out of its open face, y up, z along its width.
    // The face is turned outward, as a cat's is.
    float3 earLocal(float3 q) {
        float3 d = q - EAR_B;
        return float3(0.927 * d.x + 0.375 * d.z, d.y, -0.375 * d.x + 0.927 * d.z);
    }
    float earDish(float3 e) { return sdEllipsoid(e - EAR_DISH_C, EAR_DISH_R); }
    float sdEar(float3 e) {
        // A cone pressed flat from front to back, with a shallow dish in its face.
        float3 f = float3(e.x / EAR_FLAT, e.y, e.z);
        float d = stick(f, float3(0.0), float3(EAR_TIP.x / EAR_FLAT, EAR_TIP.y, EAR_TIP.z), 0.112, 0.021) * EAR_FLAT;
        return smax(d, -earDish(e), 0.018);
    }

    float sdHeadFur(float3 pl) {
        float3 q = float3(pl.x, pl.y, abs(pl.z));
        float d = sdEllipsoid(pl, SKULL_R);
        d = smin(d, length(q - float3(0.05, -0.085, 0.145)) - 0.12, 0.08);
        d = smin(d, sdEllipsoid(pl - MUZZLE_C, float3(0.07, 0.052, 0.09)), 0.05);
        d = smin(d, sdEar(earLocal(q)), 0.03);
        return d;
    }

    float sdTorso(float3 p, constant Cat &u) {
        float d = stick(p, u.hip.xyz, u.chest.xyz, u.torsoR.x, u.torsoR.y);
        return smin(d, sdEllipsoid(p - u.belly.xyz, u.bellyR.xyz), 0.1);
    }

    float3 pawCentre(int i, constant Cat &u) { return u.legF[i].xyz + float3(PAW_FORWARD, 0.0, 0.0); }

    float sdLegs(float3 p, constant Cat &u) {
        float d = 1e5;
        for (int i = 0; i < 4; i++) {
            float leg = stick(p, u.legJ[i].xyz, u.legK[i].xyz, u.legR.x, u.legR.y);
            leg = smin(leg, stick(p, u.legK[i].xyz, u.legF[i].xyz, u.legR.y, u.legR.z), 0.03);
            leg = smin(leg, sdEllipsoid(p - pawCentre(i, u), PAW_R), 0.025);
            if (i >= 2) leg = smin(leg, length(p - u.legJ[i].xyz) - u.build.x, 0.05);
            d = min(d, leg);
        }
        return d;
    }

    float sdBody(float3 p, constant Cat &u) { return smin(sdTorso(p, u), sdLegs(p, u), 0.04); }

    // s is how far along the tail the nearest point is, 0 at the body.
    float sdTail(float3 p, constant Cat &u, thread float &s) {
        float d = 1e5;
        s = 0.0;
        for (int i = 0; i < 7; i++) {
            float3 a = u.tail[i].xyz;
            float3 ba = u.tail[i + 1].xyz - a;
            float3 pa = p - a;
            float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
            float t = (float(i) + h) / 7.0;
            float r = mix(u.tailR.x, u.tailR.y, t) + u.tailR.z * smoothstep(0.72, 1.0, t);
            float di = length(pa - ba * h) - r;
            if (di < d) { d = di; s = t; }
        }
        return d;
    }

    float sdPeekPaw(float3 p, constant Cat &u) {
        float3 pp = float3(p.x, p.y, abs(p.z)) - u.peekPaw.xyz;
        return sdEllipsoid(pp, float3(0.066, 0.052, 0.084));
    }

    float sdWhiskers(float3 q) {
        float3 a = float3(0.205, -0.088, 0.066);
        float d = stick(q, a, float3(0.2, -0.05, 0.29), 0.0034, 0.0013);
        d = min(d, stick(q, a + float3(0.0, -0.012, 0.004), float3(0.195, -0.1, 0.315), 0.0034, 0.0013));
        d = min(d, stick(q, a + float3(0.0, -0.024, 0.0), float3(0.185, -0.15, 0.285), 0.0034, 0.0013));
        return d;
    }

    float sdFur(float3 p, float3 pl, bool paws, constant Cat &u) {
        float tailS;
        float d = sdBody(p, u);
        d = smin(d, sdHeadFur(pl), u.build.y);
        d = smin(d, sdTail(p, u, tailS), 0.04);
        if (paws) d = smin(d, sdPeekPaw(p, u), 0.012);
        return d;
    }

    // The distance to the cat and what is nearest. The whiskers are left out
    // where only the cat's bulk matters.
    float2 map(float3 p, bool fine, bool paws, constant Cat &u) {
        float3 pl = toHead(p, u);
        float3 q = float3(pl.x, pl.y, abs(pl.z));
        float2 res = float2(sdFur(p, pl, paws, u), MAT_FUR);
        float nose = sdEllipsoid(pl - NOSE_C, float3(0.019, 0.015, 0.028));
        if (nose < res.x) res = float2(nose, MAT_NOSE);
        if (fine) {
            float whiskers = sdWhiskers(q);
            if (whiskers < res.x) res = float2(whiskers, MAT_WHISKER);
        }
        return res;
    }

    float3 calcNormal(float3 p, bool fine, bool paws, constant Cat &u) {
        float2 e = float2(1.0, -1.0) * 0.0012;
        return normalize(e.xyy * map(p + e.xyy, fine, paws, u).x + e.yyx * map(p + e.yyx, fine, paws, u).x +
                         e.yxy * map(p + e.yxy, fine, paws, u).x + e.xxx * map(p + e.xxx, fine, paws, u).x);
    }

    float softShadow(float3 ro, float3 rd, bool paws, constant Cat &u) {
        float res = 1.0;
        float t = 0.02;
        for (int i = 0; i < 26; i++) {
            float h = map(ro + rd * t, false, paws, u).x;
            res = min(res, 8.0 * h / t);
            t += clamp(h, 0.015, 0.08);
            if (res < 0.005 || t > 1.7) break;
        }
        return clamp(res, 0.0, 1.0);
    }

    float calcAO(float3 p, float3 n, bool paws, constant Cat &u) {
        float occ = 0.0;
        float sca = 1.0;
        for (int i = 0; i < 5; i++) {
            float h = 0.012 + 0.042 * float(i);
            occ += (h - map(p + n * h, false, paws, u).x) * sca;
            sca *= 0.75;
        }
        return clamp(1.0 - 2.0 * occ, 0.0, 1.0);
    }

    // The line of the mouth, in the face's plane: a short stroke under the nose
    // and a half circle to each side.
    float mouthLine(float3 pl) {
        float2 m = float2(abs(pl.z), pl.y);
        float2 a = float2(0.0, -0.068), b = float2(0.0, -0.093);
        float2 pa = m - a, ba = b - a;
        float d = length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
        float2 c = float2(0.024, -0.093);
        float2 mc = m - c;
        float arc = abs(length(mc) - 0.024);
        if (mc.y > 0.0) arc = min(length(m - b), length(m - (c + float2(0.024, 0.0))));
        return min(d, arc);
    }

    float foreheadMarks(float3 pl) {
        float gate = smoothstep(0.085, 0.115, pl.y) * smoothstep(-0.06, -0.02, pl.x) * (1.0 - smoothstep(0.1, 0.16, pl.x));
        float z = abs(pl.z);
        float w = 0.0125 * (1.0 - 0.4 * smoothstep(0.02, 0.16, pl.x));
        float mid = 1.0 - smoothstep(w - 0.004, w, z);
        float side = 1.0 - smoothstep(w - 0.004, w, abs(z - 0.047 - 0.06 * pl.x));
        return gate * max(mid, side);
    }

    // Two short marks on each cheek, behind the eye.
    float cheekMarks(float3 q) {
        float2 m = float2(q.x, q.y);
        float2 a = float2(0.125, -0.02), b = float2(0.03, -0.035);
        float2 pa = m - a, ba = b - a;
        float d = length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
        a = float2(0.115, -0.07); b = float2(0.03, -0.1);
        pa = m - a; ba = b - a;
        d = min(d, length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)));
        return (1.0 - smoothstep(0.006, 0.01, d)) * smoothstep(0.16, 0.19, q.z);
    }

    // The colour of the coat at p: where it is light, striped or pink.
    float3 furAlbedo(float3 p, float3 pl, bool paws, constant Cat &u) {
        float3 q = float3(pl.x, pl.y, abs(pl.z));
        float tailS;
        float dH = sdHeadFur(pl);
        float dB = sdBody(p, u);
        float dT = sdTail(p, u, tailS);
        float wHead = 1.0 - smoothstep(-0.012, 0.012, dH - min(dB, dT));
        float wTail = (1.0 - smoothstep(-0.012, 0.012, dT - min(dB, dH))) * (1.0 - wHead);
        float wBody = clamp(1.0 - wHead - wTail, 0.0, 1.0);

        // The body: a light chest and paws, and stripes that come down from the spine.
        float3 ax = u.chest.xyz - u.hip.xyz;
        float len = length(ax);
        ax /= len;
        float3 upT = normalize(float3(-ax.y, ax.x, 0.0));
        float3 rel = p - u.hip.xyz;
        float along = dot(rel, ax);
        float up = dot(rel, upT);
        float legD = sdLegs(p, u);
        float onTorso = 1.0 - smoothstep(-0.012, 0.012, sdTorso(p, u) - legD);
        float3 fromBib = p - (u.chest.xyz + ax * 0.1 - upT * 0.075);
        float bib = (1.0 - smoothstep(-0.004, 0.006, sdEllipsoid(float3(dot(fromBib, ax), dot(fromBib, upT), p.z),
                                                                  float3(0.115, 0.15, 0.1)))) * onTorso;
        float sock = 0.0;
        for (int i = 0; i < 4; i++) {
            sock = max(sock, 1.0 - smoothstep(0.064, 0.072, length((p - pawCentre(i, u)) * float3(1.0, 1.25, 1.0))));
        }
        float bodyLight = max(bib, sock);
        float legBand = 0.0;
        for (int i = 0; i < 4; i++) {
            float own = 1.0 - smoothstep(0.0, 0.012, stick(p, u.legJ[i].xyz, u.legK[i].xyz, u.legR.x, u.legR.y) - legD);
            float r = length(p - u.legJ[i].xyz);
            float bands = smoothstep(0.55, 0.8, sin(r * 62.0 - 2.4)) * smoothstep(0.07, 0.09, r) * (1.0 - smoothstep(0.19, 0.2, r));
            legBand = max(legBand, bands * own);
        }
        legBand *= 1.0 - onTorso;
        float wobble = 0.022 * sin(up * 24.0 + abs(p.z) * 9.0);
        float band = sin((along + wobble) * 40.0 + 0.6);
        float threshold = mix(0.97, 0.3, smoothstep(-0.02, 0.15, up));
        float bodyStripe = smoothstep(threshold, threshold + 0.12, band) * smoothstep(-0.04, 0.0, up) * onTorso;

        // The tail: rings and a light tip.
        float ring = smoothstep(0.55, 0.7, sin(tailS * 27.0 - 1.2)) * smoothstep(0.12, 0.2, tailS);
        float tip = smoothstep(0.875, 0.895, tailS);

        // The head: a light muzzle and chin, marks on the forehead.
        float muzzle = 1.0 - smoothstep(0.0, 0.012, sdEllipsoid(pl - MUZZLE_C - float3(0.0, -0.012, 0.0), float3(0.086, 0.07, 0.108)));
        float marks = foreheadMarks(pl);

        float light = wBody * bodyLight + wTail * tip + wHead * muzzle;
        float stripe = wBody * max(bodyStripe, legBand) + wTail * ring * (1.0 - tip) + wHead * max(marks, cheekMarks(q));
        if (paws) {
            float paw = 1.0 - smoothstep(-0.004, 0.008, sdPeekPaw(p, u));
            light = max(light, paw);
            stripe *= 1.0 - paw;
        }

        float3 col = mix(u.fur.xyz, u.stripe.xyz, stripe * u.finish.x * (1.0 - light));
        col = mix(col, u.light.xyz, light);

        // The dish of the ear.
        float3 e = earLocal(q);
        float pink = (1.0 - smoothstep(0.004, 0.014, earDish(e))) * smoothstep(0.0, 0.01, e.x) * wHead;
        col = mix(col, u.ear.xyz, pink);

        // The mouth, and the toes of the paws that hold the edge.
        float mouth = (1.0 - smoothstep(0.003, 0.0052, mouthLine(pl))) * smoothstep(0.14, 0.17, pl.x) * wHead;
        col = mix(col, u.line.xyz, mouth * 0.9);
        if (paws) {
            float3 pp = float3(p.x, p.y, abs(p.z)) - u.peekPaw.xyz;
            float toe = (1.0 - smoothstep(0.0028, 0.005, abs(abs(pp.z) - 0.026))) * smoothstep(0.02, 0.04, pp.x) *
                        (1.0 - smoothstep(0.012, 0.03, pp.y));
            col = mix(col, u.line.xyz, toe * 0.45);
        }
        return col;
    }

    // The painted eye. Returns how much of the sample is eye (0 outside); uv is
    // the place in the eye, -1..1 across it.
    float eyeShape(float3 q, thread float2 &uv) {
        float3 d = q - EYE_P;
        uv = float2(dot(d, EYE_H), dot(d, EYE_V)) / EYE_SIZE;
        float front = step(-0.09, dot(d, EYE_N));
        return (1.0 - smoothstep(0.96, 1.04, length(uv))) * front;
    }

    // lid comes back 1 where a lid covers the eye, lash 1 on the dark line of
    // the lid's edge.
    float3 eyeAlbedo(float2 uv, float side, constant Cat &u, thread float &lid, thread float &lash,
                     thread float &shine) {
        float r = length(uv);
        float2 gaze = side > 0.0 ? u.gaze.xy : u.gaze.zw;
        float2 c = float2(0.1 - side * gaze.x, gaze.y);
        float2 d = uv - c;

        float3 col = mix(u.iris.xyz, u.irisRim.xyz, smoothstep(0.2, 1.0, length(d)));
        float2 pupilR = float2(0.3 + 0.26 * u.eyes.y, 0.58 + 0.12 * u.eyes.y);
        float pupil = 1.0 - smoothstep(0.93, 1.07, length(d / pupilR));
        col = mix(col, u.pupil.xyz, pupil);
        col *= mix(1.0, 0.72, smoothstep(0.0, 1.0, uv.y));
        // The rim is heavier along the top, like a lash line.
        float rim = mix(0.09, 0.2, smoothstep(-0.3, 0.9, uv.y));
        float onRim = smoothstep(1.0 - rim - 0.04, 1.0 - rim + 0.04, r);
        col = mix(col, u.line.xyz * 0.55, onRim);

        // Two painted highlights: a large one up and to the viewer's left, a small one opposite.
        // They stand where the light does.
        float across = 0.3 * side * u.extent.z;
        float2 h1 = (uv - float2(-across, 0.36)) / float2(0.2, 0.17);
        float2 h2 = (uv - float2(across, -0.34)) / float2(0.085, 0.085);
        shine = max(1.0 - smoothstep(0.85, 1.1, length(h1)), 0.6 * (1.0 - smoothstep(0.8, 1.15, length(h2)))) * (1.0 - onRim);

        // Open, the lid's edge is above the eye. Closed, it is a line that sags.
        float closed = -0.2 + 0.42 * uv.x * uv.x;
        float edge = mix(1.3, closed, u.eyes.x);
        float upper = smoothstep(edge - 0.04, edge + 0.04, uv.y);
        float lower = (1.0 - smoothstep(closed - 0.22, closed - 0.14, uv.y)) * smoothstep(0.6, 1.0, u.eyes.x);
        lid = max(upper, lower);
        lash = smoothstep(edge - 0.22, edge - 0.14, uv.y) * (1.0 - upper) * smoothstep(0.0, 0.08, u.eyes.x);
        return col;
    }

    // One sample of the picture: its colour times its opacity, and its opacity.
    fragment float4 catFragment(CatVertex in [[stage_in]], constant Cat &u [[buffer(0)]]) {
        float2 at = in.position.xy + u.picture.zw;
        float2 uv = float2(at.x / u.picture.x * 2.0 - 1.0, 1.0 - at.y / u.picture.y * 2.0);
        float3 camR = u.camR.xyz, camU = u.camU.xyz, rd = u.camF.xyz;
        float3 ro = u.center.xyz + camR * (uv.x * u.extent.x) + camU * (uv.y * u.extent.y) - rd * 4.0;

        int part = int(u.build.z + 0.5);
        bool eyesOnly = u.build.w > 0.5;
        // A cat without its paws on the edge is drawn and lit as if it had none.
        bool paws = u.peekPaw.w > 0.5 && part != 1;
        // The paws alone lie in front of the head's picture, which moves
        // behind them: they carry none of its whiskers and none of its eyes.
        bool fine = part != 2;

        float t = 0.0;
        float mat = -1.0;
        for (int i = 0; i < 200; i++) {
            float2 m = map(ro + rd * t, fine, paws, u);
            if (m.x < 0.0004) { mat = m.y; break; }
            t += m.x * 0.8;
            if (t > 8.0) break;
        }
        if (mat < 0.0) return float4(0.0);

        float3 p = ro + rd * t;
        float only = 1.0;
        if (part == 2) {
            // Whole on the paws, and fading where they melt into the cheeks.
            only = 1.0 - smoothstep(0.0015, 0.007, sdPeekPaw(p, u));
            if (only <= 0.0) return float4(0.0);
        }

        float3 n = calcNormal(p, fine, paws, u);
        float3 pl = toHead(p, u);
        float3 view = -rd;
        float3 key = normalize(-0.5 * u.extent.z * camR + 0.8 * camU - 0.5 * rd);

        float3 albedo;
        float eyeShine = 0.0;
        float gloss = 0.0;
        float matte = 1.0;
        float eye = 0.0;
        if (mat == MAT_NOSE) {
            albedo = u.nose.xyz;
            gloss = 0.22;
        } else if (mat == MAT_WHISKER) {
            albedo = u.whisker.xyz;
        } else {
            albedo = furAlbedo(p, pl, paws, u);
            float side = pl.z < 0.0 ? -1.0 : 1.0;
            float2 euv;
            eye = fine ? eyeShape(float3(pl.x, pl.y, abs(pl.z)), euv) : 0.0;
            if (eye > 0.0) {
                float lid, lash, shine;
                float3 paint = eyeAlbedo(euv, side, u, lid, lash, shine);
                paint = mix(paint, u.line.xyz, lash);
                paint = mix(paint, u.fur.xyz, lid);
                albedo = mix(albedo, paint, eye);
                gloss = eye * (1.0 - lid) * (1.0 - lash);
                matte = 1.0 - gloss;
                gloss *= 1.0 - smoothstep(0.68, 0.82, length(euv));
                eyeShine = shine * eye * (1.0 - lid) * (1.0 - lash);
            }
        }
        if (eyesOnly && eye <= 0.0) return float4(0.0);

        float ao = calcAO(p, n, paws, u);
        float shadow = softShadow(p + n * 0.008, key, paws, u);
        float diffuse = clamp((dot(n, key) + 0.3) / 1.3, 0.0, 1.0) * mix(0.3, 1.0, shadow);
        float sky = 0.5 + 0.5 * dot(n, camU);
        float under = clamp(-dot(n, camU), 0.0, 1.0);

        float3 light = float3(1.0, 0.96, 0.9) * 1.12 * diffuse;
        light += float3(0.72, 0.76, 0.9) * 0.46 * sky * ao;
        light += float3(1.0, 0.75, 0.55) * 0.16 * under * ao;
        // Fill light keeps the coat's own colour, so that the shaded side does not go gray.
        float3 col = albedo * light + albedo * albedo * 0.22 * ao;

        // The sheen of short fur at grazing angles.
        float fresnel = pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 3.0);
        col += mix(albedo, float3(1.0), 0.35) * fresnel * 0.3 * u.finish.y * (0.35 + 0.65 * sky) * matte;

        if (mat == MAT_WHISKER) col = u.whisker.xyz * (0.72 + 0.28 * sky);

        if (gloss > 0.0) {
            float3 h = normalize(key + view);
            float ndh = clamp(dot(n, h), 0.0, 1.0);
            col += float3(1.0) * (pow(ndh, 90.0) * 0.5 + pow(ndh, 18.0) * 0.1) * gloss;
            col = mix(col, float3(1.0), eyeShine * 0.95);
        }

        col = pow(saturate(col), float3(1.0 / 2.2));
        return float4(col * only, only);
    }

    // xy: where the piece starts in the picture, in pixels. z: the samples
    // along one side of a pixel.
    struct Reduce {
        float4 piece;
    };

    // A pixel of the picture: the mean of its samples.
    fragment float4 reduceFragment(CatVertex in [[stage_in]], texture2d<float> samples [[texture(0)]],
                                   constant Reduce &r [[buffer(0)]]) {
        int side = int(r.piece.z + 0.5);
        uint2 first = uint2(in.position.xy - r.piece.xy) * uint(side);
        float4 sum = float4(0.0);
        for (int y = 0; y < side; y++) {
            for (int x = 0; x < side; x++) {
                sum += samples.read(first + uint2(uint(x), uint(y)));
            }
        }
        return sum / float(side * side);
    }
    """
}
