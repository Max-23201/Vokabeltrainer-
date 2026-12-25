/// Shader für Staub und Licht (Metal Shading Language).
///
/// Der Quelltext liegt als Text vor und wird beim Start übersetzt. So braucht das Projekt in Xcode
/// keine zusätzlich geladene Metal-Toolchain.
///
/// Jedes Foto besteht aus Zehntausenden Kacheln. Steht `progress` auf 0, liegen sie nahtlos aneinander und
/// zeigen das Foto. Steigt der Wert, läuft eine Front durchs Bild: Kacheln glimmen, lösen sich und treiben davon.
/// Die Bewegung hängt nur von `progress` ab. Sie lässt sich also jederzeit zurückdrehen, und das Foto heilt wieder.
enum DustShaders {
    static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    static float h1(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float3 h3(float2 p) { return float3(h1(p), h1(p + 17.13), h1(p + 41.71)); }
    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(h1(i), h1(i + float2(1, 0)), f.x), mix(h1(i + float2(0, 1)), h1(i + float2(1, 1)), f.x), f.y);
    }
    static float fbm(float2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 7.7) * 0.29 + noise(p * 4.3 + 3.1) * 0.16; }
    static float2 swirl(float2 p, float t) {
        return float2(sin(p.y * 1.7 + t * 1.1) + 0.6 * sin(p.y * 3.9 - t * 1.7 + p.x),
                      cos(p.x * 1.5 - t * 0.9) + 0.6 * cos(p.x * 3.3 + t * 1.4 + p.y));
    }
    static float4 place(float2 p, float2 view) { return float4(p / view * float2(2, -2) + float2(-1, 1), 0, 1); }

    // ───────── Foto ─────────

    struct Card {
        float4 viewSize;      // Bildschirm xy, Karte xy
        float4 centerOffset;  // Mitte xy, Verschiebung xy
        float4 grid;          // Kacheln xy, Pixelbreite, Vierteldrehungen
        float4 uv;            // Ausschnitt: Ursprung xy, Größe zw
        float4 rotation;      // x, y, z, Größe
        float4 state;         // Fortschritt, Zeit, Saat, Eckenradius
        float4 look;          // Helligkeit, Licht, Glanz, Deckkraft
    };

    struct CardPoint {
        float4 position [[position]];
        float2 uv;
        float2 corner;
        float2 cell [[flat]];
        float loose [[flat]];
        float heat [[flat]];
    };

    vertex CardPoint cardVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]], constant Card &u [[buffer(0)]]) {
        float2 view = u.viewSize.xy, size = u.viewSize.zw, grid = u.grid.xy;
        float progress = u.state.x, time = u.state.y, seed = u.state.z;
        int columns = int(grid.x), rows = int(grid.y);
        int n = columns * rows - 1 - int(instanceID);           // was sich zuerst löst, liegt oben
        float2 ij = float2(n % columns, n / columns);
        float2 q = float2(vertexID & 1, vertexID >> 1), c = (ij + 0.5) / grid;
        float aspect = size.y / size.x;
        float3 r = h3(ij + seed * 3.7);

        float order = (1.0 - c.x) * 0.60 + fbm(c * float2(3.4, 3.4 * aspect) + seed) * 0.40 + (c.y - 0.5) * 0.10 + (r.x - 0.5) * 0.05;
        const float softness = 0.46;
        float l = clamp((progress * (1.05 + softness) - order) / softness, 0.0, 1.0);

        float2 tile = size / grid, p = (c - 0.5) * size;
        float grain = mix(1.0, mix(0.95, 0.34, r.y), smoothstep(0.0, 0.22, l)) * (1.0 - smoothstep(0.55, 1.0, l) * 0.75);
        float2 corner = (q - 0.5) * tile * (l > 0.0 ? grain * 1.04 : 1.0);
        float e = l * l * (1.6 - 0.6 * l);
        float2 w = swirl(c * float2(3.2, 3.2 * aspect) + seed + r.xy * 0.5, time * 0.9 + l * 2.2);
        float2 d = float2(-u.centerOffset.z * 0.62 * min(1.0, l * 2.2), 0.0)   // Staub bleibt hinter der Karte zurück
                 + float2(-34.0, -150.0) * e * (0.30 + r.x)                     // Aufwind
                 + w * (30.0 + 78.0 * r.z) * l * (1.0 + l * 0.5)
                 + float2(0.0, 70.0) * l * l * l * r.y;                         // ein Teil rieselt
        float z = (r.z * r.z - 0.16) * 620.0 * e;

        float3 v = float3(p + d + corner, z);
        float cz = cos(u.rotation.z), sz = sin(u.rotation.z), cy = cos(u.rotation.y), sy = sin(u.rotation.y);
        float cx = cos(u.rotation.x), sx = sin(u.rotation.x);
        v.xy = float2x2(float2(cz, sz), float2(-sz, cz)) * v.xy;
        v.xz = float2x2(float2(cy, -sy), float2(sy, cy)) * v.xz;
        v.yz = float2x2(float2(cx, sx), float2(-sx, cx)) * v.yz;
        v *= u.rotation.w;
        float perspective = 1050.0 / (1050.0 - min(v.z, 860.0));

        CardPoint out;
        out.position = place(u.centerOffset.xy + u.centerOffset.zw + v.xy * perspective, view);
        out.uv = (ij + q) / grid;
        out.corner = q * 2.0 - 1.0;
        out.cell = c;
        out.loose = l;
        out.heat = r.x;
        return out;
    }

    static float roundedRect(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + r;
        return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
    }

    // Videos liegen oft gedreht im Speicher.
    static float2 turned(float2 uv, int quarter) {
        if (quarter == 1) return float2(uv.y, 1.0 - uv.x);
        if (quarter == 2) return 1.0 - uv;
        if (quarter == 3) return float2(1.0 - uv.y, uv.x);
        return uv;
    }

    fragment float4 cardFragment(CardPoint in [[stage_in]], constant Card &u [[buffer(0)]], texture2d<float> photo [[texture(0)]]) {
        constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 size = u.viewSize.zw;
        float pixel = u.grid.z, light = u.look.y;
        float free = smoothstep(0.0, 0.16, in.loose);
        float2 uv = clamp(mix(in.uv, in.cell, free), 0.001, 0.999);
        float3 color = photo.sample(smooth, u.uv.xy + turned(uv, int(u.grid.w + 0.5)) * u.uv.zw).rgb;
        float2 local = in.loose > 0.0 ? in.cell : in.uv;
        float alpha = 1.0 - smoothstep(-pixel, pixel * 0.2, roundedRect((local - 0.5) * size, size * 0.5, u.state.w));
        if (in.loose > 0.0) alpha *= 1.0 - smoothstep(0.62, 1.05, length(in.corner) * mix(0.72, 1.0, free));   // Kachel wird Korn

        // Licht von rechts, Glanz wandert über den Abzug
        float g = (in.uv.x * 0.86 + in.uv.y * 0.34) - u.look.z;
        float gloss = exp(-g * g * 22.0) * 0.24 + exp(-g * g * 260.0) * 0.16;
        color += float3(1.0, 0.95, 0.80) * gloss * light * (1.0 - free);
        color = mix(color, color * float3(1.08, 1.04, 0.93) + float3(0.16, 0.13, 0.06) * in.uv.x * in.uv.x, light * 0.7);

        // Glut an der Abbruchkante
        float ember = smoothstep(0.0, 0.04, in.loose) * (1.0 - smoothstep(0.04, 0.20, in.loose));
        color = mix(color, float3(1.0, 0.30 + 0.36 * in.heat, 0.08 + 0.22 * in.heat * in.heat), ember * 0.78) * (1.0 + ember * 0.5);
        color *= u.look.x;
        alpha *= (1.0 - smoothstep(0.66, 1.0, in.loose)) * u.look.w;
        return float4(color * alpha, alpha * (1.0 - ember * 0.45));
    }

    // ───────── Körner, die Zahlen und Wörter bilden ─────────

    struct Grain {
        packed_float2 start;
        packed_float2 goal;
        packed_float3 color;
        packed_float4 random;
    };

    struct GrainScene {
        float4 view;        // Breite, Höhe, Zeit, Bildschirmskala
        float4 look;        // Korngröße, Beginn des Sammelns, Auflösen, –
        float4 fingers[6];  // Ort xy, Kraft
    };

    struct GrainPoint {
        float4 position [[position]];
        float size [[point_size]];
        float3 color [[flat]];
        float alpha [[flat]];
    };

    vertex GrainPoint grainVertex(uint id [[vertex_id]], const device Grain *grains [[buffer(0)]], constant GrainScene &u [[buffer(1)]]) {
        Grain grain = grains[id];
        float2 start = grain.start, goal = grain.goal;
        float4 r = grain.random;
        float time = u.view.z;
        float wait = r.x * 0.30 + (start.y / u.view.y) * 0.30;
        float k1 = clamp((time - wait) / 0.9, 0.0, 1.0);
        k1 = k1 * k1 * (3.0 - 2.0 * k1);
        float k2 = clamp((time - u.look.y - r.y * 0.75) / 1.15, 0.0, 1.0);
        k2 = k2 < 0.5 ? 4.0 * k2 * k2 * k2 : 1.0 - pow(-2.0 * k2 + 2.0, 3.0) / 2.0;
        float2 w = swirl(start * 0.0085 + r.zw * 1.4, time * 0.8);
        float2 loose = start + (w * (46.0 + 70.0 * r.z) + float2(0.0, -60.0 - 90.0 * r.w)) * k1;
        float2 p = mix(loose, goal, k2) + swirl(goal * 0.010 + r.xy * 2.0, time * 0.6) * sin(k2 * M_PI_F) * 46.0;
        p += float2(sin(time * 1.9 + r.z * 50.0), cos(time * 1.6 + r.w * 50.0)) * 0.55 * k2;
        for (int i = 0; i < 6; i++) {
            float2 d = p - u.fingers[i].xy;
            float m = dot(d, d);
            p += (d / sqrt(m + 40.0)) * u.fingers[i].z * exp(-m / 3600.0) * (46.0 + 38.0 * r.x) * k2;
        }
        // Verwehen: Wenn die Seite verlassen wird, trägt der Wind alles nach rechts oben davon.
        float gone = clamp(u.look.z * 1.5 - r.x * 0.5, 0.0, 1.0);
        p += (float2(260.0, -170.0) * (0.35 + r.y) + w * 60.0) * gone * gone;
        float z = (r.z - 0.45) * sin(min(1.0, k1) * M_PI_F * 0.5) * (1.0 - k2);

        GrainPoint out;
        out.position = place(p, u.view.xy);
        out.size = u.look.x * u.view.w * mix(1.35, 0.78 + 0.5 * r.x, k2) * (1.0 + z * 1.6) * (1.0 - gone * 0.6);
        out.color = grain.color;
        out.alpha = 1.0 - smoothstep(0.35, 1.0, gone);
        return out;
    }

    fragment float4 grainFragment(GrainPoint in [[stage_in]], float2 point [[point_coord]]) {
        float alpha = (1.0 - smoothstep(0.72, 1.0, length(point * 2.0 - 1.0))) * in.alpha;
        return float4(in.color * alpha, alpha);
    }

    // ───────── Schwebeteilchen, die von gelöschten Fotos übrig bleiben ─────────

    struct Mote {
        packed_float4 place;   // Ort xy, Saat, Geburt
        packed_float4 color;
    };

    struct MoteScene { float4 view; float4 look; };   // Breite, Höhe, Zeit, Skala | Licht, Deckkraft

    vertex GrainPoint moteVertex(uint id [[vertex_id]], const device Mote *motes [[buffer(0)]], constant MoteScene &u [[buffer(1)]]) {
        float4 m = motes[id].place;
        float s = m.z, age = u.view.z - m.w, t = u.view.z * 0.16;
        float2 p = m.xy + float2(sin(t * (1.0 + s) + s * 40.0) * 70.0 + sin(t * 2.3 + s * 9.0) * 22.0,
                                 cos(t * (0.8 + s) + s * 23.0) * 90.0 + sin(t * 1.7 + s * 31.0) * 26.0 - age * 2.0 * s);
        float2 area = u.view.xy + 80.0;
        p += 40.0;
        p = p - area * floor(p / area) - 40.0;
        float n = fract(s * 7.31);

        GrainPoint out;
        out.position = place(p, u.view.xy);
        out.size = (1.6 + 3.6 * n * n * n + 1.2 * u.look.x) * u.view.w;
        out.color = float4(motes[id].color).rgb * (1.0 + u.look.x * 0.9);
        out.alpha = smoothstep(0.5, 2.2, age) * (0.30 + 0.45 * (0.5 + 0.5 * sin(u.view.z * (0.7 + s) + s * 60.0))) * (1.0 - n * 0.35) * u.look.y;
        return out;
    }

    fragment float4 moteFragment(GrainPoint in [[stage_in]], float2 point [[point_coord]]) {
        float alpha = (1.0 - smoothstep(0.15, 1.0, length(point * 2.0 - 1.0))) * in.alpha;
        return float4(in.color * alpha, alpha * 0.6);
    }

    // ───────── Licht von rechts, Glut von links ─────────

    struct Light { float4 view; float4 power; };   // Breite, Höhe, Zeit, – | rechts, links

    struct LightPoint { float4 position [[position]]; float2 uv; };

    vertex LightPoint lightVertex(uint id [[vertex_id]]) {
        float2 v = float2(id & 1, id >> 1);
        LightPoint out;
        out.position = float4(v * 2.0 - 1.0, 0.0, 1.0);
        out.uv = float2(v.x, 1.0 - v.y);
        return out;
    }

    fragment float4 lightFragment(LightPoint in [[stage_in]], constant Light &u [[buffer(0)]]) {
        float2 view = u.view.xy, p = in.uv * view;
        float time = u.view.z, right = u.power.x, left = u.power.y;
        float3 color = float3(0.0);
        if (right > 0.001) {
            float2 d = float2(view.x * (1.18 - 0.10 * right), view.y * 0.40) - p;
            float distance = length(d) / view.x, angle = atan2(d.y, d.x);
            float rays = fbm(float2(angle * 7.0 + time * 0.05, time * 0.12)) * 0.8 + fbm(float2(angle * 19.0 - time * 0.09, 3.0)) * 0.5;
            float glow = exp(-distance * distance * 2.7) * 1.05 + exp(-distance * 1.9) * rays * 0.55;
            color += float3(1.0, 0.90, 0.62) * glow * right;
        }
        if (left > 0.001) {
            float d = p.x / view.x;
            float glow = exp(-d * d * 22.0) * (0.35 + 0.65 * fbm(float2(p.y * 0.006, time * 0.35))) * left;
            color += float3(1.0, 0.24, 0.08) * glow * 0.40;
        }
        color += (h1(p + time) - 0.5) / 255.0 * 1.5 * step(0.001, right + left);   // gegen Streifen im Verlauf
        return float4(max(color, 0.0), 0.0);                                       // Deckkraft 0: Licht addiert sich
    }
    """#
}
