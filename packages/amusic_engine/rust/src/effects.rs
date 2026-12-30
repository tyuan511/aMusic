//! One-tap sound effects that need real DSP (spatializers, modulated FDN
//! reverbs, harmonic exciters, psychoacoustic bass, analog saturation,
//! dynamic leveling, split-band chorus).
//!
//! Everything runs on interleaved stereo `f32` at the device sample rate and is
//! allocation-free after construction, so it is safe inside the audio callback.

use std::f64::consts::PI;

use crate::hrir_data::{HRIR, HRIR_COUNT, HRIR_LEN, HRIR_RATE, HRIR_STEP_DEG};

/// Which effect is on. The numbers are the C ABI values.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u32)]
pub enum Effect {
    #[default]
    None = 0,
    /// Headphone spatializer: DFE binaural virtualizer, bass anchor, natural room.
    Surround3d = 1,
    /// Smooth 360-degree binaural orbit with DFE min-phase HRIR + fractional ITD.
    Rotate360 = 2,
    /// Intimate LiveHouse: stereo early reflections + modulated 8-ch Hadamard FDN.
    LiveHouse = 3,
    /// Hi-res silky even+odd harmonic exciter + subtle high-frequency air width.
    Exciter = 4,
    /// Split-band 4-voice quadrature chorus (bass stays dry and tight).
    Chorus = 5,
    /// Psychoacoustic sub-bass harmonic punch generator + headroom trim.
    SuperBass = 6,
    /// Intimate mid-focused vocal clarity (gentle M/S vocal-band focus).
    ClearVocal = 7,
    /// Warm triode tube + tape saturation & subtle analog stereo cross-glue.
    WarmAnalog = 8,
    /// Ethereal modulated chorus into long airy FDN reverb (dry stays clear).
    Dream = 9,
    /// Tasteful retro tube radio: smooth band-limiting, warm saturation, focused stereo.
    VintageRadio = 10,
    /// Late-night smooth stereo RMS dynamic range compressor + sub-rumble filter.
    NightListening = 11,
    /// Intimate wooden studio early reflections + short natural room ambience.
    AcousticRoom = 12,
}

impl Effect {
    pub fn from_u32(v: u32) -> Self {
        match v {
            1 => Self::Surround3d,
            2 => Self::Rotate360,
            3 => Self::LiveHouse,
            4 => Self::Exciter,
            5 => Self::Chorus,
            6 => Self::SuperBass,
            7 => Self::ClearVocal,
            8 => Self::WarmAnalog,
            9 => Self::Dream,
            10 => Self::VintageRadio,
            11 => Self::NightListening,
            12 => Self::AcousticRoom,
            _ => Self::None,
        }
    }
}

// ---------------------------------------------------------------- biquad

#[derive(Clone, Copy, Default)]
struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    z1: f64,
    z2: f64,
}

impl Biquad {
    fn from_coeffs(b0: f64, b1: f64, b2: f64, a0: f64, a1: f64, a2: f64) -> Self {
        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    fn clamp_freq(fs: f64, f: f64) -> f64 {
        f.clamp(10.0, fs * 0.45)
    }

    fn highpass(fs: f64, f: f64, q: f64) -> Self {
        let w = 2.0 * PI * Self::clamp_freq(fs, f) / fs;
        let (c, a) = (w.cos(), w.sin() / (2.0 * q));
        Self::from_coeffs(
            (1.0 + c) / 2.0,
            -(1.0 + c),
            (1.0 + c) / 2.0,
            1.0 + a,
            -2.0 * c,
            1.0 - a,
        )
    }

    fn lowpass(fs: f64, f: f64, q: f64) -> Self {
        let w = 2.0 * PI * Self::clamp_freq(fs, f) / fs;
        let (c, a) = (w.cos(), w.sin() / (2.0 * q));
        Self::from_coeffs(
            (1.0 - c) / 2.0,
            1.0 - c,
            (1.0 - c) / 2.0,
            1.0 + a,
            -2.0 * c,
            1.0 - a,
        )
    }

    fn bandpass(fs: f64, f: f64, q: f64) -> Self {
        let w = 2.0 * PI * Self::clamp_freq(fs, f) / fs;
        let (c, a) = (w.cos(), w.sin() / (2.0 * q));
        Self::from_coeffs(a, 0.0, -a, 1.0 + a, -2.0 * c, 1.0 - a)
    }

    fn peaking(fs: f64, f: f64, q: f64, gain_db: f64) -> Self {
        let a = 10f64.powf(gain_db / 40.0);
        let w = 2.0 * PI * Self::clamp_freq(fs, f) / fs;
        let (c, alpha) = (w.cos(), w.sin() / (2.0 * q));
        Self::from_coeffs(
            1.0 + alpha * a,
            -2.0 * c,
            1.0 - alpha * a,
            1.0 + alpha / a,
            -2.0 * c,
            1.0 - alpha / a,
        )
    }

    fn high_shelf(fs: f64, f: f64, gain_db: f64) -> Self {
        let a = 10f64.powf(gain_db / 40.0);
        let w = 2.0 * PI * Self::clamp_freq(fs, f) / fs;
        let (c, s) = (w.cos(), w.sin());
        let alpha = s / 2.0 * 2f64.sqrt(); // shelf slope 1
        let k = 2.0 * a.sqrt() * alpha;
        Self::from_coeffs(
            a * ((a + 1.0) + (a - 1.0) * c + k),
            -2.0 * a * ((a - 1.0) + (a + 1.0) * c),
            a * ((a + 1.0) + (a - 1.0) * c - k),
            (a + 1.0) - (a - 1.0) * c + k,
            2.0 * ((a - 1.0) - (a + 1.0) * c),
            (a + 1.0) - (a - 1.0) * c - k,
        )
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        let x = x as f64;
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y as f32
    }
}

/// First-order DC blocker (~10 Hz) to remove any offset from asymmetric saturation.
#[derive(Clone, Copy)]
struct DcBlocker {
    r: f32,
    x1: f32,
    y1: f32,
}

impl DcBlocker {
    fn new(fs: u32) -> Self {
        let r = (1.0 - (2.0 * PI * 10.0 / fs as f64)).clamp(0.9, 0.9995) as f32;
        Self {
            r,
            x1: 0.0,
            y1: 0.0,
        }
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        let y = x - self.x1 + self.r * self.y1;
        self.x1 = x;
        self.y1 = y;
        y
    }
}

/// Simple 1-pole low-pass smoother for damping reflections or wet chorus highs.
#[derive(Clone, Copy)]
struct OnePoleLp {
    a: f32,
    y: f32,
}

impl OnePoleLp {
    fn new(fs: u32, cutoff_hz: f64) -> Self {
        let w = (-2.0 * PI * cutoff_hz.clamp(20.0, fs as f64 * 0.45) / fs as f64).exp();
        Self {
            a: (1.0 - w) as f32,
            y: 0.0,
        }
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        self.y += self.a * (x - self.y);
        self.y
    }
}

/// Fixed length delay line with an integer tap.
#[derive(Clone)]
struct Delay {
    buf: Vec<f32>,
    idx: usize,
}

impl Delay {
    fn new(len: usize) -> Self {
        Self {
            buf: vec![0.0; len.max(1)],
            idx: 0,
        }
    }

    #[inline]
    fn push(&mut self, x: f32) -> f32 {
        let out = self.buf[self.idx];
        self.buf[self.idx] = x;
        self.idx += 1;
        if self.idx == self.buf.len() {
            self.idx = 0;
        }
        out
    }
}

/// Power-of-two ring buffer supporting fractional linear-interpolated reads.
struct ModDelay {
    buf: Vec<f32>,
    pos: usize,
    mask: usize,
}

impl ModDelay {
    fn new(max_frames: usize) -> Self {
        let n = (max_frames + 4).next_power_of_two();
        Self {
            buf: vec![0.0; n],
            pos: 0,
            mask: n - 1,
        }
    }

    #[inline]
    fn write(&mut self, x: f32) {
        self.buf[self.pos] = x;
        self.pos = (self.pos + 1) & self.mask;
    }

    /// Sample written `delay` frames ago (`delay >= 1.0`), linearly interpolated.
    #[inline]
    fn read(&self, delay: f32) -> f32 {
        let at = self.pos as f32 - delay;
        let floor = at.floor();
        let frac = at - floor;
        let i = (floor as isize as usize) & self.mask;
        let a = self.buf[i];
        let b = self.buf[(i + 1) & self.mask];
        a + (b - a) * frac
    }

    /// Sample written `delay` integer frames ago (`delay >= 1`).
    #[inline]
    fn read_int(&self, delay: usize) -> f32 {
        self.buf[self.pos.wrapping_sub(delay) & self.mask]
    }
}

/// Sine LFO returning -1..1; `phase` is in turns.
struct Lfo {
    phase: f32,
    inc: f32,
}

impl Lfo {
    fn new(fs: u32, hz: f32, phase: f32) -> Self {
        Self {
            phase: phase.rem_euclid(1.0),
            inc: hz / fs as f32,
        }
    }

    #[inline]
    fn next(&mut self) -> f32 {
        let v = (self.phase * std::f32::consts::TAU).sin();
        self.phase += self.inc;
        if self.phase >= 1.0 {
            self.phase -= 1.0;
        }
        v
    }
}

/// Short Schroeder allpass diffuser (used to smear transients before FDN reverb).
struct Diffuser {
    buf: Vec<f32>,
    idx: usize,
    g: f32,
}

impl Diffuser {
    fn new(len: usize, g: f32) -> Self {
        Self {
            buf: vec![0.0; len.max(1)],
            idx: 0,
            g,
        }
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        let d = self.buf[self.idx];
        let v = x + d * self.g;
        self.buf[self.idx] = v;
        self.idx += 1;
        if self.idx == self.buf.len() {
            self.idx = 0;
        }
        d - v * self.g
    }
}

// -------------------------------------------------- stereo early reflections

/// 6-tap diffused stereo early reflections with natural wall high-frequency damping.
struct EarlyReflections {
    line: [ModDelay; 2],
    taps_l: [(usize, f32, usize); 6], // (delay_frames, gain, src_ch)
    taps_r: [(usize, f32, usize); 6],
    lp: [OnePoleLp; 2],
}

impl EarlyReflections {
    fn new(fs: u32, scale: f32, wall_cutoff_hz: f64) -> Self {
        let f = fs as f32 / 1000.0;
        let ms = |t: f32| ((t * scale * f).round() as usize).max(1);
        let max = ms(38.0) + 4;
        // Alternating ipsilateral / contralateral reflections with natural decay.
        let taps_l = [
            (ms(6.7), 0.34, 0),
            (ms(10.9), -0.26, 1),
            (ms(15.3), 0.24, 0),
            (ms(19.8), -0.20, 1),
            (ms(25.1), 0.17, 0),
            (ms(31.4), -0.14, 1),
        ];
        let taps_r = [
            (ms(7.3), 0.34, 1),
            (ms(11.6), -0.26, 0),
            (ms(16.1), 0.24, 1),
            (ms(21.2), -0.20, 0),
            (ms(26.7), 0.17, 1),
            (ms(33.1), -0.14, 0),
        ];
        Self {
            line: [ModDelay::new(max), ModDelay::new(max)],
            taps_l,
            taps_r,
            lp: [
                OnePoleLp::new(fs, wall_cutoff_hz),
                OnePoleLp::new(fs, wall_cutoff_hz),
            ],
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        self.line[0].write(l);
        self.line[1].write(r);
        let mut el = 0.0f32;
        for &(d, g, ch) in &self.taps_l {
            el += self.line[ch].read_int(d) * g;
        }
        let mut er = 0.0f32;
        for &(d, g, ch) in &self.taps_r {
            er += self.line[ch].read_int(d) * g;
        }
        (self.lp[0].process(el), self.lp[1].process(er))
    }
}

// ------------------------------------------------ 8-ch modulated Hadamard FDN

/// Studio-grade 8-channel modulated Hadamard FDN reverb.
///
/// Compared to Freeverb's parallel mono combs, an orthogonal Hadamard feedback
/// matrix with stereo input diffusion and subtle delay modulation eliminates
/// metallic ringing, preserves stereo imaging, and keeps bass clean via input
/// high-pass filtering.
struct FdnReverb {
    predelay: [Delay; 2],
    in_hp: [Biquad; 2],
    diff: [[Diffuser; 2]; 2],
    lines: [ModDelay; 8],
    base_delay: [f32; 8],
    mod_depth: f32,
    lfos: [Lfo; 8],
    gains: [f32; 8],
    damp: f32,
    lp_state: [f32; 8],
    dc: [DcBlocker; 8],
}

/// Mutually prime delay lengths at 44.1 kHz (~25.6 ms .. 59.2 ms).
const FDN_PRIMES: [usize; 8] = [1129, 1307, 1493, 1699, 1907, 2131, 2371, 2609];

impl FdnReverb {
    /// `rt60` in seconds, `damp` in 0..1 (higher = warmer/faster high decay),
    /// `predelay_ms` initial gap, `hp_hz` low-cut on the reverb send.
    fn new(fs: u32, rt60: f32, damp: f32, predelay_ms: f32, hp_hz: f64) -> Self {
        let scale = fs as f64 / 44100.0;
        let pre = ((fs as f64 * predelay_ms as f64 / 1000.0).round() as usize).max(1);
        let mod_depth = (fs as f32 * 0.00045).max(1.0); // +-0.45 ms gentle modulation

        let mut base_delay = [0.0f32; 8];
        let mut gains = [0.0f32; 8];
        let lines = std::array::from_fn(|i| {
            let d = (FDN_PRIMES[i] as f64 * scale).round().max(16.0);
            base_delay[i] = d as f32;
            let delay_sec = d / fs as f64;
            // Exact per-line decay gain for target RT60: 10^(-3 * T / RT60).
            gains[i] = 10f64
                .powf(-3.0 * delay_sec / (rt60.max(0.15) as f64))
                .clamp(0.0, 0.96) as f32;
            ModDelay::new(d as usize + mod_depth.ceil() as usize + 8)
        });

        let lfos = std::array::from_fn(|i| {
            Lfo::new(fs, 0.31 + 0.053 * i as f32, i as f32 / 8.0)
        });

        let dlen = |ms: f64| ((fs as f64 * ms / 1000.0).round() as usize).max(1);
        Self {
            predelay: [Delay::new(pre), Delay::new(pre)],
            in_hp: [
                Biquad::highpass(fs as f64, hp_hz, 0.707),
                Biquad::highpass(fs as f64, hp_hz, 0.707),
            ],
            diff: [
                [Diffuser::new(dlen(4.3), 0.55), Diffuser::new(dlen(7.1), 0.55)],
                [Diffuser::new(dlen(4.9), 0.55), Diffuser::new(dlen(7.9), 0.55)],
            ],
            lines,
            base_delay,
            mod_depth,
            lfos,
            gains,
            damp: damp.clamp(0.05, 0.85),
            lp_state: [0.0; 8],
            dc: std::array::from_fn(|_| DcBlocker::new(fs)),
        }
    }

    #[inline]
    fn hadamard8(v: &mut [f32; 8]) {
        // Stage 1
        for i in (0..8).step_by(2) {
            let (a, b) = (v[i], v[i + 1]);
            v[i] = a + b;
            v[i + 1] = a - b;
        }
        // Stage 2
        for i in (0..8).step_by(4) {
            for j in 0..2 {
                let (a, b) = (v[i + j], v[i + j + 2]);
                v[i + j] = a + b;
                v[i + j + 2] = a - b;
            }
        }
        // Stage 3 + 1/sqrt(8) normalisation
        const NORM: f32 = std::f32::consts::FRAC_1_SQRT_2 * 0.5; // 1/sqrt(8)
        for j in 0..4 {
            let (a, b) = (v[j], v[j + 4]);
            v[j] = (a + b) * NORM;
            v[j + 4] = (a - b) * NORM;
        }
    }

    /// Returns stereo wet reverb signal.
    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let mut xl = self.in_hp[0].process(self.predelay[0].push(l));
        let mut xr = self.in_hp[1].process(self.predelay[1].push(r));
        xl = self.diff[0][0].process(xl);
        xl = self.diff[0][1].process(xl);
        xr = self.diff[1][0].process(xr);
        xr = self.diff[1][1].process(xr);

        let mut y = [0.0f32; 8];
        let keep = 1.0 - self.damp;
        for i in 0..8 {
            let d = (self.base_delay[i] + self.mod_depth * self.lfos[i].next()).max(2.0);
            let raw = self.lines[i].read(d);
            // Per-line high-frequency damping + DC safety.
            self.lp_state[i] = raw * keep + self.lp_state[i] * self.damp;
            y[i] = self.dc[i].process(self.lp_state[i]) * self.gains[i];
        }

        let mut fb = y;
        Self::hadamard8(&mut fb);

        // Stereo injection with alternating polarity for smooth density.
        const IN_GAIN: f32 = 0.65;
        let sl = xl * IN_GAIN;
        let sr = xr * IN_GAIN;
        self.lines[0].write(fb[0] + sl);
        self.lines[1].write(fb[1] + sr);
        self.lines[2].write(fb[2] - sl);
        self.lines[3].write(fb[3] - sr);
        self.lines[4].write(fb[4] + sl);
        self.lines[5].write(fb[5] + sr);
        self.lines[6].write(fb[6] - sl);
        self.lines[7].write(fb[7] - sr);

        // Decorrelated stereo taps, calibrated for lush audible studio wet level.
        let out_l = 0.68 * (y[0] + y[2] - y[4] - y[6]) + 0.28 * (y[1] - y[3]);
        let out_r = 0.68 * (y[1] + y[3] - y[5] - y[7]) + 0.28 * (y[0] - y[2]);
        (out_l, out_r)
    }
}

// -------------------------------------------------- DFE minimum-phase HRTF

/// Tiny in-place radix-2 complex FFT (used once when constructing the HRIR bank).
fn fft_inplace(re: &mut [f64], im: &mut [f64], inverse: bool) {
    let n = re.len();
    let mut j = 0usize;
    for i in 1..n {
        let mut bit = n >> 1;
        while j & bit != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if i < j {
            re.swap(i, j);
            im.swap(i, j);
        }
    }
    let mut len = 2;
    while len <= n {
        let ang = (if inverse { 2.0 } else { -2.0 }) * PI / len as f64;
        let (wlen_re, wlen_im) = (ang.cos(), ang.sin());
        for i in (0..n).step_by(len) {
            let (mut w_re, mut w_im) = (1.0, 0.0);
            for k in 0..(len / 2) {
                let u_re = re[i + k];
                let u_im = im[i + k];
                let vr = re[i + k + len / 2];
                let vi = im[i + k + len / 2];
                let v_re = vr * w_re - vi * w_im;
                let v_im = vr * w_im + vi * w_re;
                re[i + k] = u_re + v_re;
                im[i + k] = u_im + v_im;
                re[i + k + len / 2] = u_re - v_re;
                im[i + k + len / 2] = u_im - v_im;
                let next_w_re = w_re * wlen_re - w_im * wlen_im;
                w_im = w_re * wlen_im + w_im * wlen_re;
                w_re = next_w_re;
            }
        }
        len <<= 1;
    }
    if inverse {
        let inv_n = 1.0 / n as f64;
        for i in 0..n {
            re[i] *= inv_n;
            im[i] *= inv_n;
        }
    }
}

const DFE_TAPS_44K: usize = 64;

/// Diffuse-field equalized, perceptually softened, minimum-phase KEMAR HRIR bank.
///
/// Removing the common ear-canal/speaker coloration (DFE) restores full bass and
/// neutral tonal balance on headphones, while minimum-phase alignment eliminates
/// comb-filtering flutter when interpolating across azimuths (ITD is applied
/// separately with a smooth fractional delay line).
struct DfeHrirBank {
    len: usize,
    /// `[azimuth index 0..=18][ear 0=left, 1=right][tap]`
    kernels: Vec<[Vec<f32>; 2]>,
}

impl DfeHrirBank {
    fn new(fs: u32) -> Self {
        const N: usize = 256;
        // 1. FFT all 19 azimuths x 2 ears.
        let mut mag = vec![[[0.0f64; N]; 2]; HRIR_COUNT];
        let mut df_pow = [0.0f64; N];
        let mut w_sum = 0.0f64;

        for idx in 0..HRIR_COUNT {
            let w = if idx == 0 || idx == HRIR_COUNT - 1 {
                1.0
            } else {
                2.0
            };
            for ear in 0..2 {
                let mut re = [0.0f64; N];
                let mut im = [0.0f64; N];
                for t in 0..HRIR_LEN {
                    re[t] = HRIR[idx][ear][t] as f64 * (1.0 / 32768.0);
                }
                fft_inplace(&mut re, &mut im, false);
                for k in 0..N {
                    let p = re[k] * re[k] + im[k] * im[k];
                    mag[idx][ear][k] = p.sqrt();
                    df_pow[k] += w * p;
                }
            }
            w_sum += 2.0 * w;
        }

        // 2. Regularized inverse diffuse-field magnitude.
        let mut df_mag = [0.0f64; N];
        for k in 0..N {
            df_mag[k] = (df_pow[k] / w_sum).sqrt();
        }
        let mean_mag: f64 = df_mag[1..N / 2].iter().sum::<f64>() / (N / 2 - 1) as f64;
        let reg = 0.08 * mean_mag;
        let mut inv_df = [0.0f64; N];
        for k in 0..N {
            inv_df[k] = 1.0 / (df_mag[k] * df_mag[k] + reg * reg).sqrt();
        }

        // 3. Reconstruct softened (gamma = 0.65) minimum-phase 64-tap kernels at 44.1k,
        //    then resample to device rate.
        let ratio = fs as f64 / HRIR_RATE as f64;
        let len = ((DFE_TAPS_44K as f64 * ratio).ceil() as usize).max(1);
        let resample = |src: &[f64; DFE_TAPS_44K]| -> Vec<f32> {
            let at = |i: isize| src[i.clamp(0, DFE_TAPS_44K as isize - 1) as usize];
            (0..len)
                .map(|n| {
                    let t = n as f64 / ratio;
                    let i = t.floor();
                    let f = t - i;
                    let i = i as isize;
                    let (p0, p1, p2, p3) = (at(i - 1), at(i), at(i + 1), at(i + 2));
                    let v = p1
                        + 0.5
                            * f
                            * (p2 - p0
                                + f * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3
                                    + f * (3.0 * (p1 - p2) + p3 - p0)));
                    (v / ratio) as f32
                })
                .collect()
        };

        let mut kernels = Vec::with_capacity(HRIR_COUNT);
        for idx in 0..HRIR_COUNT {
            let mut pair_44k = [[0.0f64; DFE_TAPS_44K]; 2];
            for ear in 0..2 {
                let mut re = [0.0f64; N];
                let mut im = [0.0f64; N];
                for k in 0..N {
                    // Clamp extreme dummy-head pinna notches to -10 dB and soften with gamma=0.65
                    // so spatial cues remain vivid without individual KEMAR coloration.
                    let m = (mag[idx][ear][k] * inv_df[k]).clamp(0.32, 3.0).powf(0.65);
                    re[k] = m.ln();
                }
                fft_inplace(&mut re, &mut im, true);
                // Minimum-phase cepstrum window.
                let mut c_re = [0.0f64; N];
                let mut c_im = [0.0f64; N];
                c_re[0] = re[0];
                for k in 1..N / 2 {
                    c_re[k] = 2.0 * re[k];
                    c_im[k] = 2.0 * im[k];
                }
                c_re[N / 2] = re[N / 2];
                fft_inplace(&mut c_re, &mut c_im, false);
                for k in 0..N {
                    let e = c_re[k].exp();
                    re[k] = e * c_im[k].cos();
                    im[k] = e * c_im[k].sin();
                }
                fft_inplace(&mut re, &mut im, true);
                for t in 0..DFE_TAPS_44K {
                    pair_44k[ear][t] = re[t];
                }
                // Gentle raised-cosine tail fade over last 12 samples.
                for i in 0..12 {
                    let w = 0.5 * (1.0 + (PI * (i + 1) as f64 / 13.0).cos());
                    pair_44k[ear][DFE_TAPS_44K - 12 + i] *= w;
                }
            }
            // Gently level total bilateral power across azimuths so back (180 deg)
            // keeps natural loudness instead of dropping 5 dB.
            let e_tot: f64 = pair_44k[0]
                .iter()
                .chain(&pair_44k[1])
                .map(|x| x * x)
                .sum();
            let norm = (2.0 / e_tot.max(1e-9)).sqrt();
            // Partial normalization (0.75) preserves subtle natural front/back depth.
            let scale_az = 1.0 + (norm - 1.0) * 0.75;
            for ear in 0..2 {
                for x in &mut pair_44k[ear] {
                    *x *= scale_az;
                }
            }
            kernels.push([resample(&pair_44k[0]), resample(&pair_44k[1])]);
        }

        Self { len, kernels }
    }

    /// Blends the two nearest minimum-phase kernels for `azimuth` degrees
    /// (0 front, +90 right, 180 back, -90 left).
    fn blend(&self, azimuth: f64, out: &mut [Vec<f32>; 2]) {
        let az = azimuth.rem_euclid(360.0);
        let (mirror, a) = if az > 180.0 {
            (true, 360.0 - az)
        } else {
            (false, az)
        };
        let pos = a / HRIR_STEP_DEG as f64;
        let i = (pos.floor() as usize).min(HRIR_COUNT - 1);
        let j = (i + 1).min(HRIR_COUNT - 1);
        let f = (pos - i as f64) as f32;
        for ear in 0..2 {
            let src = if mirror { 1 - ear } else { ear };
            let (ka, kb) = (&self.kernels[i][src], &self.kernels[j][src]);
            for ((o, &x), &y) in out[ear].iter_mut().zip(ka).zip(kb) {
                *o = x + (y - x) * f;
            }
        }
    }

    /// Continuous Woodworth-Schlosberg ITD in seconds for `azimuth` degrees.
    /// Positive means source is on the right (so left ear is delayed).
    #[inline]
    fn itd_seconds(azimuth_deg: f64) -> f64 {
        let rad = azimuth_deg.to_radians();
        // Fold azimuth into [-pi/2, pi/2] (front/back symmetry of spherical head).
        let phi = rad.sin().asin();
        // Head radius 8.75 cm / speed of sound 343 m/s -> max ITD ~0.655 ms.
        (0.0875 / 343.0) * (phi + phi.sin())
    }
}

/// FIR over the last `len` samples, one input channel.
struct Fir {
    hist: Vec<f32>,
    pos: usize,
    len: usize,
}

impl Fir {
    fn new(len: usize) -> Self {
        Self {
            hist: vec![0.0; len * 2],
            pos: 0,
            len,
        }
    }

    #[inline]
    fn push(&mut self, x: f32) {
        self.pos = if self.pos == 0 {
            self.len - 1
        } else {
            self.pos - 1
        };
        self.hist[self.pos] = x;
        self.hist[self.pos + self.len] = x;
    }

    #[inline]
    fn dot(&self, kernel: &[f32]) -> f32 {
        let h = &self.hist[self.pos..self.pos + self.len];
        let mut acc = [0.0f32; 4];
        for (hc, kc) in h.chunks_exact(4).zip(kernel.chunks_exact(4)) {
            for i in 0..4 {
                acc[i] += hc[i] * kc[i];
            }
        }
        let rem = h.len() - h.len() % 4;
        let tail: f32 = h[rem..]
            .iter()
            .zip(&kernel[rem..])
            .map(|(a, b)| a * b)
            .sum();
        acc[0] + acc[1] + acc[2] + acc[3] + tail
    }
}

// ------------------------------------------------------------ the effects

/// 1. 3D环绕: Frequency-aware out-of-head binaural virtualizer.
///
/// Keeps sub/low-bass (<140 Hz) phase-coherent and solid, anchors center vocals
/// cleanly without +-30 deg comb-filter hollowing, dramatically expands and
/// externalizes the stereo soundstage with DFE binaural cues, subtle Haas
/// stereo depth, diffused stereo early reflections, and airy surrounding FDN.
struct Surround3d {
    bass_lp: [Biquad; 2],
    side_pres: Biquad,
    side_air: Biquad,
    /// DFE binaural kernels for virtual wide speakers at ±45 deg.
    kernel: [[Vec<f32>; 2]; 2],
    fir: [Fir; 2],
    /// Micro-Haas delay (~0.55 ms) on a slice of the expanded side for
    /// out-of-head width without hollowing the center vocal.
    haas_l: Delay,
    haas_r: Delay,
    early: EarlyReflections,
    reverb: FdnReverb,
    air: [Biquad; 2],
}

impl Surround3d {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        let bank = DfeHrirBank::new(fs);
        let mut kernel = [
            [vec![0.0; bank.len], vec![0.0; bank.len]],
            [vec![0.0; bank.len], vec![0.0; bank.len]],
        ];
        bank.blend(-45.0, &mut kernel[0]);
        bank.blend(45.0, &mut kernel[1]);
        let h_l = ((f * 0.00055).round() as usize).max(1);
        let h_r = ((f * 0.00085).round() as usize).max(1);
        Self {
            bass_lp: [Biquad::lowpass(f, 140.0, 0.707), Biquad::lowpass(f, 140.0, 0.707)],
            side_pres: Biquad::peaking(f, 2800.0, 0.9, 2.5),
            side_air: Biquad::high_shelf(f, 8000.0, 2.5),
            kernel,
            fir: [Fir::new(bank.len), Fir::new(bank.len)],
            haas_l: Delay::new(h_l),
            haas_r: Delay::new(h_r),
            early: EarlyReflections::new(fs, 0.92, 6500.0),
            reverb: FdnReverb::new(fs, 0.72, 0.40, 12.0, 240.0),
            air: [Biquad::high_shelf(f, 9500.0, 1.5), Biquad::high_shelf(f, 9500.0, 1.5)],
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        // 1. Complementary bass split: keep <140 Hz solid and punchy.
        let lo_l = self.bass_lp[0].process(l);
        let lo_r = self.bass_lp[1].process(r);
        let hi_l = l - lo_l;
        let hi_r = r - lo_r;

        // 2. Keep center vocal crisp and un-combed while strongly widening and
        //    externalizing the stereo soundstage.
        let m = (hi_l + hi_r) * 0.5;
        let s_raw = (hi_l - hi_r) * 0.5;
        let s_shaped = self.side_air.process(self.side_pres.process(s_raw));
        let s_wide = s_shaped * 1.65;

        // Binaural DFE virtualization on the outer stage (gentle cross-ear cues
        // without collapsing stereo width).
        let vl = m * 0.28 + s_wide;
        let vr = m * 0.28 - s_wide;
        self.fir[0].push(vl);
        self.fir[1].push(vr);
        let bl = self.fir[0].dot(&self.kernel[0][0]) + self.fir[1].dot(&self.kernel[1][0]);
        let br = self.fir[0].dot(&self.kernel[0][1]) + self.fir[1].dot(&self.kernel[1][1]);

        // Subtle decorrelated micro-Haas wrap for genuine 3D out-of-head feel.
        let hl = self.haas_l.push(s_shaped) * 0.35;
        let hr = self.haas_r.push(-s_shaped) * 0.35;

        let direct_l = m * 0.72 + bl * 0.45 + s_wide * 0.75 + hl;
        let direct_r = m * 0.72 + br * 0.45 - s_wide * 0.75 + hr;

        // Spacious stereo early reflections + airy surrounding FDN room.
        let (el, er) = self.early.process(hi_l + s_raw * 0.5, hi_r - s_raw * 0.5);
        let (rl, rr) = self.reverb.process(hi_l + s_raw * 0.4, hi_r - s_raw * 0.4);

        let out_l = lo_l * 1.02 + direct_l * 0.94 + el * 0.26 + rl * 0.24;
        let out_r = lo_r * 1.02 + direct_r * 0.94 + er * 0.26 + rr * 0.24;
        (self.air[0].process(out_l), self.air[1].process(out_r))
    }
}

/// 2. 360°环绕: Smooth DFE min-phase binaural orbit + continuous fractional ITD.
struct Rotate360 {
    fs: f32,
    bass_lp: [Biquad; 2],
    bank: DfeHrirBank,
    fir: Fir,
    kernel: [Vec<f32>; 2],
    itd_delay: [ModDelay; 2],
    phase: f64,
    step: f64,
    reverb: FdnReverb,
    countdown: u32,
}

const ROTATE_PERIOD: f64 = 8.0;
const ROTATE_BLOCK: u32 = 32;

impl Rotate360 {
    fn new(fs: u32) -> Self {
        let bank = DfeHrirBank::new(fs);
        let len = bank.len;
        let max_itd = ((fs as f64 * 0.0012).ceil() as usize) + 4;
        Self {
            fs: fs as f32,
            bass_lp: [
                Biquad::lowpass(fs as f64, 120.0, 0.707),
                Biquad::lowpass(fs as f64, 120.0, 0.707),
            ],
            fir: Fir::new(len),
            kernel: [vec![0.0; len], vec![0.0; len]],
            bank,
            itd_delay: [ModDelay::new(max_itd), ModDelay::new(max_itd)],
            phase: 0.0,
            step: 360.0 / (ROTATE_PERIOD * fs as f64),
            reverb: FdnReverb::new(fs, 0.80, 0.40, 10.0, 240.0),
            countdown: 0,
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        if self.countdown == 0 {
            self.bank.blend(self.phase, &mut self.kernel);
            self.countdown = ROTATE_BLOCK;
        }
        self.countdown -= 1;
        self.phase += self.step;
        if self.phase >= 360.0 {
            self.phase -= 360.0;
        }

        // Keep sub-bass (<120 Hz) grounded with gentle orbital pull.
        let lo_l = self.bass_lp[0].process(l);
        let lo_r = self.bass_lp[1].process(r);
        let hi_l = l - lo_l;
        let hi_r = r - lo_r;

        let m = (hi_l + hi_r) * 0.5;
        let s = (hi_l - hi_r) * 0.5;

        self.fir.push(m);
        let raw_l = self.fir.dot(&self.kernel[0]);
        let raw_r = self.fir.dot(&self.kernel[1]);

        // Smooth per-sample fractional ITD + gentle reinforcing ILD pan curve
        // so the 360-degree planetary orbit feels unmistakable and silky.
        let sin_az = self.phase.to_radians().sin() as f32;
        let pan_l = (1.0 - 0.34 * sin_az).max(0.45);
        let pan_r = (1.0 + 0.34 * sin_az).max(0.45);

        let itd_frames = DfeHrirBank::itd_seconds(self.phase) as f32 * self.fs;
        let (dl, dr) = if itd_frames >= 0.0 {
            (1.0 + itd_frames, 1.0)
        } else {
            (1.0, 1.0 - itd_frames)
        };
        self.itd_delay[0].write(raw_l * pan_l);
        self.itd_delay[1].write(raw_r * pan_r);
        let orb_l = self.itd_delay[0].read(dl);
        let orb_r = self.itd_delay[1].read(dr);

        // Preserve stereo ambience around the orbiting center.
        let hi_out_l = orb_l * 0.96 + s * 0.65;
        let hi_out_r = orb_r * 0.96 - s * 0.65;

        let (rl, rr) = self.reverb.process(hi_out_l, hi_out_r);
        let lo_m = (lo_l + lo_r) * 0.5;
        let bl = lo_m * (1.0 - 0.25 * sin_az) + (lo_l - lo_m) * 0.65;
        let br = lo_m * (1.0 + 0.25 * sin_az) + (lo_r - lo_m) * 0.65;

        (
            bl * 0.96 + hi_out_l + rl * 0.16,
            br * 0.96 + hi_out_r + rr * 0.16,
        )
    }
}

/// 3. LiveHouse现场: Energetic intimate music venue.
struct LiveHouse {
    punch: [Biquad; 2],
    demud: [Biquad; 2],
    presence: [Biquad; 2],
    air: [Biquad; 2],
    bass_lp: [Biquad; 2],
    early: EarlyReflections,
    reverb: FdnReverb,
}

impl LiveHouse {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            punch: [
                Biquad::peaking(f, 92.0, 1.0, 2.2),
                Biquad::peaking(f, 92.0, 1.0, 2.2),
            ],
            demud: [
                Biquad::peaking(f, 270.0, 1.2, -1.5),
                Biquad::peaking(f, 270.0, 1.2, -1.5),
            ],
            presence: [
                Biquad::peaking(f, 3200.0, 1.0, 1.8),
                Biquad::peaking(f, 3200.0, 1.0, 1.8),
            ],
            air: [
                Biquad::high_shelf(f, 9000.0, 1.5),
                Biquad::high_shelf(f, 9000.0, 1.5),
            ],
            bass_lp: [Biquad::lowpass(f, 170.0, 0.707), Biquad::lowpass(f, 170.0, 0.707)],
            early: EarlyReflections::new(fs, 1.05, 5800.0),
            reverb: FdnReverb::new(fs, 1.15, 0.36, 18.0, 200.0),
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let tl = self.air[0].process(
            self.presence[0].process(self.demud[0].process(self.punch[0].process(l))),
        );
        let tr = self.air[1].process(
            self.presence[1].process(self.demud[1].process(self.punch[1].process(r))),
        );

        // Lively stage width above 170 Hz.
        let lo_l = self.bass_lp[0].process(tl);
        let lo_r = self.bass_lp[1].process(tr);
        let hi_l = tl - lo_l;
        let hi_r = tr - lo_r;
        let m = (hi_l + hi_r) * 0.5;
        let s = (hi_l - hi_r) * 0.5 * 1.25;
        let dl = lo_l + m + s;
        let dr = lo_r + m - s;

        let (el, er) = self.early.process(dl, dr);
        let (wl, wr) = self.reverb.process(dl, dr);
        (
            dl * 0.86 + el * 0.30 + wl * 0.44,
            dr * 0.86 + er * 0.30 + wr * 0.44,
        )
    }
}

/// 4. 高解析人声 Exciter: Silky even+odd harmonic sheen + subtle airy stereo width.
struct Exciter {
    pre: [Biquad; 2],
    post_hp: [Biquad; 2],
    post_lp: [Biquad; 2],
    dc: [DcBlocker; 2],
}

impl Exciter {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            pre: [
                Biquad::highpass(f, 3200.0, 0.707),
                Biquad::highpass(f, 3200.0, 0.707),
            ],
            post_hp: [
                Biquad::highpass(f, 6000.0, 0.707),
                Biquad::highpass(f, 6000.0, 0.707),
            ],
            post_lp: [
                Biquad::lowpass(f, 18000.0, 0.707),
                Biquad::lowpass(f, 18000.0, 0.707),
            ],
            dc: [DcBlocker::new(fs), DcBlocker::new(fs)],
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let mut h = [0.0f32; 2];
        for (ch, &x) in [l, r].iter().enumerate() {
            let hi = self.pre[ch].process(x);
            // Asymmetric soft saturation yields warm 2nd + crisp 3rd harmonics
            // (smoother and less brittle than pure odd-harmonic tanh).
            let d = hi * 3.8;
            let sat = (d + 0.32 * d * d).tanh() * 0.30;
            let clean = self.dc[ch].process(sat);
            h[ch] = self.post_lp[ch].process(self.post_hp[ch].process(clean));
        }
        // Subtle stereo air spread on the generated harmonics only.
        let hm = (h[0] + h[1]) * 0.5;
        let hs = (h[0] - h[1]) * 0.5 * 1.35;
        (l + (hm + hs) * 0.52, r + (hm - hs) * 0.52)
    }
}

/// 5. 合唱: Split-band 4-voice quadrature studio dimension chorus.
///
/// Passes the full dry signal phase-intact so bass (<240 Hz) stays 100% tight,
/// while high-passing the wet send into 4 quadrature-LFO stereo voices.
struct Chorus {
    wet_hp: [Biquad; 2],
    line: [ModDelay; 2],
    lfo: [[Lfo; 2]; 2],
    wet_lp: [OnePoleLp; 2],
    base: f32,
    depth: f32,
    wet: f32,
    dry: f32,
}

impl Chorus {
    fn new(fs: u32, base_ms: f32, depth_ms: f32, rate: f32, wet: f32, dry: f32) -> Self {
        let f = fs as f32;
        let max = ((base_ms * 1.45 + depth_ms) * f / 1000.0) as usize + 6;
        // Quadrature LFO phases (0, 0.25, 0.5, 0.75) for lush, pitch-neutral stereo width.
        Self {
            wet_hp: [
                Biquad::highpass(fs as f64, 240.0, 0.707),
                Biquad::highpass(fs as f64, 240.0, 0.707),
            ],
            line: [ModDelay::new(max), ModDelay::new(max)],
            lfo: [
                [Lfo::new(fs, rate, 0.0), Lfo::new(fs, rate * 1.17, 0.5)],
                [Lfo::new(fs, rate * 1.09, 0.25), Lfo::new(fs, rate * 1.23, 0.75)],
            ],
            wet_lp: [OnePoleLp::new(fs, 9000.0), OnePoleLp::new(fs, 9000.0)],
            base: base_ms * f / 1000.0,
            depth: depth_ms * f / 1000.0,
            wet,
            dry,
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let send = [self.wet_hp[0].process(l), self.wet_hp[1].process(r)];

        let mut w = [0.0f32; 2];
        for ch in 0..2 {
            self.line[ch].write(send[ch]);
            let d0 = self.base + self.depth * self.lfo[ch][0].next();
            let d1 = self.base * 1.38 + self.depth * self.lfo[ch][1].next();
            let sum = 0.5 * (self.line[ch].read(d0.max(1.0)) + self.line[ch].read(d1.max(1.0)));
            w[ch] = self.wet_lp[ch].process(sum);
        }
        // Keep wet voices stereo-decorrelated so chorus widens instead of narrowing.
        let wl = w[0] - w[1] * 0.16;
        let wr = w[1] - w[0] * 0.16;
        (l * self.dry + wl * self.wet, r * self.dry + wr * self.wet)
    }
}

/// 6. 超重低音: Psychoacoustic sub-bass harmonic punch generator.
struct SuperBass {
    sub_hp: Biquad,
    sub_lp: Biquad,
    harm_hp: Biquad,
    harm_lp: Biquad,
    dc: DcBlocker,
}

impl SuperBass {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            sub_hp: Biquad::highpass(f, 34.0, 0.707),
            sub_lp: Biquad::lowpass(f, 100.0, 0.707),
            harm_hp: Biquad::highpass(f, 75.0, 0.707),
            harm_lp: Biquad::lowpass(f, 220.0, 0.707),
            dc: DcBlocker::new(fs),
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let m = (l + r) * 0.5;
        let sub = self.sub_lp.process(self.sub_hp.process(m));
        let d = sub * 3.4;
        // Asymmetric saturation emphasizes warm 2nd harmonic (octave above sub).
        let raw_h = (d + 0.50 * d * d).tanh() - d.tanh() * 0.42;
        let harm = self
            .harm_lp
            .process(self.harm_hp.process(self.dc.process(raw_h)))
            * 0.42;
        const TRIM: f32 = 0.90;
        ((l + harm) * TRIM, (r + harm) * TRIM)
    }
}

/// 7. 清澈人声: Intimate mid-focused vocal clarity.
struct ClearVocal {
    mid_bp: Biquad,
    side_bp: Biquad,
}

impl ClearVocal {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            // Focus on core vocal presence & intelligibility (450..3800 Hz).
            mid_bp: Biquad::bandpass(f, 1500.0, 0.62),
            // Gently relax competing stereo clutter in the vocal masking band.
            side_bp: Biquad::bandpass(f, 1100.0, 0.72),
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let m = (l + r) * 0.5;
        let s = (l - r) * 0.5;
        let m_out = m + self.mid_bp.process(m) * 0.28;
        let s_out = s - self.side_bp.process(s) * 0.18;
        const TRIM: f32 = 0.98;
        ((m_out + s_out) * TRIM, (m_out - s_out) * TRIM)
    }
}

/// 8. 温暖模拟: Authentic triode tube + analog tape saturation & stereo cross-glue.
struct WarmAnalog {
    dc: [DcBlocker; 2],
    xfeed_lp: [OnePoleLp; 2],
}

impl WarmAnalog {
    fn new(fs: u32) -> Self {
        Self {
            dc: [DcBlocker::new(fs), DcBlocker::new(fs)],
            xfeed_lp: [OnePoleLp::new(fs, 2200.0), OnePoleLp::new(fs, 2200.0)],
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        // Warm triode (2nd harmonic) + tape (soft-knee tanh) saturation.
        let dl = l * 1.45;
        let dr = r * 1.45;
        let sl = self.dc[0].process((dl + 0.18 * dl * dl).tanh()) * 0.76;
        let sr = self.dc[1].process((dr + 0.18 * dr * dr).tanh()) * 0.76;
        // Subtle 7% warm analog console crosstalk.
        let cl = self.xfeed_lp[0].process(sr) * 0.07;
        let cr = self.xfeed_lp[1].process(sl) * 0.07;
        (sl + cl, sr + cr)
    }
}

/// 9. 梦幻: Ethereal cloud-like modulated shimmer reverb (dry stays clear & grounded).
struct Dream {
    dry_demud: [Biquad; 2],
    send_hp: [Biquad; 2],
    chorus: Chorus,
    reverb: FdnReverb,
    wet_air: [Biquad; 2],
    wet_lp: [OnePoleLp; 2],
}

impl Dream {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            dry_demud: [
                Biquad::peaking(f, 250.0, 1.1, -1.2),
                Biquad::peaking(f, 250.0, 1.1, -1.2),
            ],
            send_hp: [
                Biquad::highpass(f, 260.0, 0.707),
                Biquad::highpass(f, 260.0, 0.707),
            ],
            // Wet-only slow silky chorus feeding the FDN reverb.
            chorus: Chorus::new(fs, 10.0, 2.8, 0.24, 0.95, 0.1),
            reverb: FdnReverb::new(fs, 2.55, 0.24, 24.0, 260.0),
            wet_air: [
                Biquad::high_shelf(f, 5000.0, 2.8),
                Biquad::high_shelf(f, 5000.0, 2.8),
            ],
            wet_lp: [OnePoleLp::new(fs, 12000.0), OnePoleLp::new(fs, 12000.0)],
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let dl = self.dry_demud[0].process(l);
        let dr = self.dry_demud[1].process(r);

        let sl = self.send_hp[0].process(l);
        let sr = self.send_hp[1].process(r);
        let (cl, cr) = self.chorus.process(sl, sr);
        let (rl, rr) = self.reverb.process(cl, cr);
        let wl = self.wet_lp[0].process(self.wet_air[0].process(rl));
        let wr = self.wet_lp[1].process(self.wet_air[1].process(rr));

        // Wide, unmistakable dreamy cloud wrapping around a clear melody.
        let wm = (wl + wr) * 0.5;
        let ws = (wl - wr) * 0.5 * 1.35;
        (dl * 0.88 + (wm + ws) * 0.65, dr * 0.88 + (wm - ws) * 0.65)
    }
}

/// 10. 复古收音机: Tasteful retro tabletop tube radio.
struct VintageRadio {
    hp: [Biquad; 2],
    lp: [Biquad; 2],
    warmth: [Biquad; 2],
    presence: [Biquad; 2],
    dc: [DcBlocker; 2],
}

impl VintageRadio {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            hp: [
                Biquad::highpass(f, 150.0, 0.78),
                Biquad::highpass(f, 150.0, 0.78),
            ],
            lp: [
                Biquad::lowpass(f, 5200.0, 0.75),
                Biquad::lowpass(f, 5200.0, 0.75),
            ],
            warmth: [
                Biquad::peaking(f, 280.0, 1.1, 2.2),
                Biquad::peaking(f, 280.0, 1.1, 2.2),
            ],
            presence: [
                Biquad::peaking(f, 2000.0, 1.1, 2.0),
                Biquad::peaking(f, 2000.0, 1.1, 2.0),
            ],
            dc: [DcBlocker::new(fs), DcBlocker::new(fs)],
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let fl = self.presence[0].process(self.warmth[0].process(self.lp[0].process(self.hp[0].process(l))));
        let fr = self.presence[1].process(self.warmth[1].process(self.lp[1].process(self.hp[1].process(r))));

        // Warm vintage tube saturation, level-matched.
        let dl = fl * 1.75;
        let dr = fr * 1.75;
        let sl = self.dc[0].process((dl + 0.20 * dl * dl).tanh()) * 0.88;
        let sr = self.dc[1].process((dr + 0.20 * dr * dr).tanh()) * 0.88;

        // Focused tabletop stereo image (45% width).
        let m = (sl + sr) * 0.5;
        let s = (sl - sr) * 0.5 * 0.45;
        (m + s, m - s)
    }
}

/// 11. 夜间聆听: Smooth stereo RMS dynamic range compressor + sub-rumble guard.
struct NightListening {
    rumble_hp: [Biquad; 2],
    atk_coeff: f32,
    rel_coeff: f32,
    env_sq: f32,
}

impl NightListening {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            rumble_hp: [
                Biquad::highpass(f, 40.0, 0.707),
                Biquad::highpass(f, 40.0, 0.707),
            ],
            atk_coeff: (-1.0 / (f * 0.012)).exp() as f32,
            rel_coeff: (-1.0 / (f * 0.180)).exp() as f32,
            env_sq: 1e-6,
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let xl = self.rumble_hp[0].process(l);
        let xr = self.rumble_hp[1].process(r);

        let p = 0.5 * (xl * xl + xr * xr);
        let coeff = if p > self.env_sq {
            self.atk_coeff
        } else {
            self.rel_coeff
        };
        self.env_sq = p + (self.env_sq - p) * coeff;

        let rms_db = 10.0 * self.env_sq.max(1e-10).log10();
        // Soft-knee 2.6:1 compression above -21 dBFS (6 dB knee).
        const THRESH: f32 = -21.0;
        const RATIO: f32 = 2.6;
        const KNEE: f32 = 6.0;
        let over = rms_db - THRESH;
        let gr_db = if over <= -KNEE * 0.5 {
            0.0
        } else if over < KNEE * 0.5 {
            let x = over + KNEE * 0.5;
            (1.0 / RATIO - 1.0) * (x * x) / (2.0 * KNEE)
        } else {
            (1.0 / RATIO - 1.0) * over
        };

        // +4.5 dB makeup lifts whisper-quiet late-night details smoothly.
        let gain = 10f32.powf((gr_db + 4.5) / 20.0);
        (xl * gain, xr * gain)
    }
}

/// 12. 原声现场: Intimate wooden studio early reflections + short warm ambience.
struct AcousticRoom {
    bass_lp: [Biquad; 2],
    early: EarlyReflections,
    reverb: FdnReverb,
}

impl AcousticRoom {
    fn new(fs: u32) -> Self {
        let f = fs as f64;
        Self {
            bass_lp: [Biquad::lowpass(f, 200.0, 0.707), Biquad::lowpass(f, 200.0, 0.707)],
            // Tighter wood-studio reflections (0.76x scale -> ~5..25 ms), warm wood damping.
            early: EarlyReflections::new(fs, 0.76, 5200.0),
            reverb: FdnReverb::new(fs, 0.62, 0.44, 11.0, 240.0),
        }
    }

    #[inline]
    fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        let lo_l = self.bass_lp[0].process(l);
        let lo_r = self.bass_lp[1].process(r);
        let hi_l = l - lo_l;
        let hi_r = r - lo_r;

        // Natural stereo studio air above 200 Hz.
        let m = (hi_l + hi_r) * 0.5;
        let s = (hi_l - hi_r) * 0.5 * 1.22;
        let dl = lo_l + m + s;
        let dr = lo_r + m - s;

        let (el, er) = self.early.process(dl, dr);
        let (wl, wr) = self.reverb.process(dl, dr);
        (
            dl * 0.90 + el * 0.28 + wl * 0.28,
            dr * 0.90 + er * 0.28 + wr * 0.28,
        )
    }
}

/// The active effect plus its state.
pub struct EffectChain {
    fs: u32,
    kind: Effect,
    surround: Option<Surround3d>,
    rotate: Option<Rotate360>,
    live: Option<LiveHouse>,
    exciter: Option<Exciter>,
    chorus: Option<Chorus>,
    super_bass: Option<SuperBass>,
    clear_vocal: Option<ClearVocal>,
    warm_analog: Option<WarmAnalog>,
    dream: Option<Dream>,
    vintage_radio: Option<VintageRadio>,
    night_listening: Option<NightListening>,
    acoustic_room: Option<AcousticRoom>,
}

impl EffectChain {
    pub fn new(fs: u32) -> Self {
        Self {
            fs,
            kind: Effect::None,
            surround: None,
            rotate: None,
            live: None,
            exciter: None,
            chorus: None,
            super_bass: None,
            clear_vocal: None,
            warm_analog: None,
            dream: None,
            vintage_radio: None,
            night_listening: None,
            acoustic_room: None,
        }
    }

    pub fn effect(&self) -> Effect {
        self.kind
    }

    /// Switches effect; the previous one's state (and reverb tail) is dropped.
    pub fn set_effect(&mut self, kind: Effect) {
        if kind == self.kind {
            return;
        }
        self.kind = kind;
        self.surround = (kind == Effect::Surround3d).then(|| Surround3d::new(self.fs));
        self.rotate = (kind == Effect::Rotate360).then(|| Rotate360::new(self.fs));
        self.live = (kind == Effect::LiveHouse).then(|| LiveHouse::new(self.fs));
        self.exciter = (kind == Effect::Exciter).then(|| Exciter::new(self.fs));
        self.chorus = (kind == Effect::Chorus)
            .then(|| Chorus::new(self.fs, 9.0, 3.2, 0.52, 0.58, 0.92));
        self.super_bass = (kind == Effect::SuperBass).then(|| SuperBass::new(self.fs));
        self.clear_vocal = (kind == Effect::ClearVocal).then(|| ClearVocal::new(self.fs));
        self.warm_analog = (kind == Effect::WarmAnalog).then(|| WarmAnalog::new(self.fs));
        self.dream = (kind == Effect::Dream).then(|| Dream::new(self.fs));
        self.vintage_radio = (kind == Effect::VintageRadio).then(|| VintageRadio::new(self.fs));
        self.night_listening =
            (kind == Effect::NightListening).then(|| NightListening::new(self.fs));
        self.acoustic_room = (kind == Effect::AcousticRoom).then(|| AcousticRoom::new(self.fs));
    }

    /// Processes interleaved stereo in place.
    pub fn process(&mut self, buf: &mut [f32]) {
        macro_rules! run {
            ($fx:expr) => {
                if let Some(fx) = $fx.as_mut() {
                    for f in buf.chunks_exact_mut(2) {
                        let (l, r) = fx.process(f[0], f[1]);
                        f[0] = l;
                        f[1] = r;
                    }
                }
            };
        }
        match self.kind {
            Effect::None => {}
            Effect::Surround3d => run!(self.surround),
            Effect::Rotate360 => run!(self.rotate),
            Effect::LiveHouse => run!(self.live),
            Effect::Exciter => run!(self.exciter),
            Effect::Chorus => run!(self.chorus),
            Effect::SuperBass => run!(self.super_bass),
            Effect::ClearVocal => run!(self.clear_vocal),
            Effect::WarmAnalog => run!(self.warm_analog),
            Effect::Dream => run!(self.dream),
            Effect::VintageRadio => run!(self.vintage_radio),
            Effect::NightListening => run!(self.night_listening),
            Effect::AcousticRoom => run!(self.acoustic_room),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FS: u32 = 44100;

    fn tone(freq: f64, secs: f64, l_gain: f32, r_gain: f32) -> Vec<f32> {
        let n = (FS as f64 * secs) as usize;
        (0..n)
            .flat_map(|i| {
                let v = (2.0 * PI * freq * i as f64 / FS as f64).sin() as f32 * 0.4;
                [v * l_gain, v * r_gain]
            })
            .collect()
    }

    /// Deterministic broadband noise; pure tones make comb/FDN resonances skew
    /// per channel, which says nothing about real music.
    fn noise(secs: f64, l_gain: f32, r_gain: f32) -> Vec<f32> {
        let mut state = 0x2545F491u32;
        let n = (FS as f64 * secs) as usize;
        (0..n)
            .flat_map(|_| {
                state = state.wrapping_mul(1664525).wrapping_add(1013904223);
                let v = ((state >> 8) as f32 / 8388608.0 - 1.0) * 0.3;
                [v * l_gain, v * r_gain]
            })
            .collect()
    }

    fn run(effect: Effect, input: &[f32]) -> Vec<f32> {
        let mut chain = EffectChain::new(FS);
        chain.set_effect(effect);
        let mut out = input.to_vec();
        chain.process(&mut out);
        out
    }

    fn rms(buf: &[f32], ch: usize) -> f64 {
        let v: Vec<f64> = buf.chunks_exact(2).map(|f| f[ch] as f64).collect();
        (v.iter().map(|x| x * x).sum::<f64>() / v.len().max(1) as f64).sqrt()
    }

    /// Magnitude of `freq` in channel `ch` (Goertzel).
    fn goertzel(buf: &[f32], ch: usize, freq: f64) -> f64 {
        let w = 2.0 * PI * freq / FS as f64;
        let coeff = 2.0 * w.cos();
        let (mut s1, mut s2) = (0.0f64, 0.0f64);
        for f in buf.chunks_exact(2) {
            let s = f[ch] as f64 + coeff * s1 - s2;
            s2 = s1;
            s1 = s;
        }
        let n = (buf.len() / 2) as f64;
        (s1 * s1 + s2 * s2 - coeff * s1 * s2).sqrt() * 2.0 / n
    }

    const ALL_EFFECTS: [Effect; 12] = [
        Effect::Surround3d,
        Effect::Rotate360,
        Effect::LiveHouse,
        Effect::Exciter,
        Effect::Chorus,
        Effect::SuperBass,
        Effect::ClearVocal,
        Effect::WarmAnalog,
        Effect::Dream,
        Effect::VintageRadio,
        Effect::NightListening,
        Effect::AcousticRoom,
    ];

    #[test]
    fn none_is_bit_exact() {
        let input = tone(440.0, 0.2, 1.0, 1.0);
        assert_eq!(run(Effect::None, &input), input);
    }

    #[test]
    fn every_effect_is_finite_bounded_and_loudness_sane() {
        let input = noise(2.0, 0.8, 0.7);
        let stereo_rms = |buf: &[f32]| -> f64 {
            let l = rms(buf, 0);
            let r = rms(buf, 1);
            ((l * l + r * r) * 0.5).sqrt()
        };
        let in_rms = stereo_rms(&input[input.len() / 2..]);
        for e in ALL_EFFECTS {
            let out = run(e, &input);
            assert!(
                out.iter().all(|s| s.is_finite() && s.abs() < 4.0),
                "{e:?} blew up"
            );
            let out_rms = stereo_rms(&out[out.len() / 2..]);
            let db = 20.0 * (out_rms / in_rms).log10();
            assert!(
                db > -5.5 && db < 4.0,
                "{e:?} loudness drifted too far: {db:+.1} dB"
            );
        }
    }

    #[test]
    fn surround_widens_the_image_preserves_bass_and_keeps_centre() {
        // Mono in the middle stays in the middle.
        let mono = noise(2.0, 1.0, 1.0);
        let out = run(Effect::Surround3d, &mono);
        let (l, r) = (rms(&out[out.len() / 2..], 0), rms(&out[out.len() / 2..], 1));
        assert!((l / r - 1.0).abs() < 0.08, "mono drifted: {l} vs {r}");

        // Bass (60 Hz) is preserved (not gutted by raw KEMAR rolloff).
        let bass = tone(60.0, 1.0, 1.0, 1.0);
        let bass_out = run(Effect::Surround3d, &bass);
        let bass_db = 20.0 * (rms(&bass_out[bass_out.len() / 2..], 0) / rms(&bass[bass.len() / 2..], 0)).log10();
        assert!(bass_db > -2.5, "surround gutted bass: {bass_db:+.1} dB");

        // A hard-left source leaks to the right ear (cross-feed / ambience) and
        // the side content is wider than before.
        let left = noise(2.0, 1.0, 0.0);
        let out = run(Effect::Surround3d, &left);
        let tail = &out[out.len() / 2..];
        assert!(rms(tail, 1) > 0.01, "no cross-feed");
        let side_in: f64 = left[left.len() / 2..]
            .chunks_exact(2)
            .map(|f| (((f[0] - f[1]) * 0.5) as f64).powi(2))
            .sum();
        let side_out: f64 = tail
            .chunks_exact(2)
            .map(|f| (((f[0] - f[1]) * 0.5) as f64).powi(2))
            .sum();
        assert!(
            side_out > side_in * 1.1,
            "side energy {side_out} vs {side_in}"
        );
    }

    #[test]
    fn rotation_moves_a_centred_source_around_the_head() {
        let secs = 8.0;
        let mono = tone(1000.0, secs, 1.0, 1.0);
        let out = run(Effect::Rotate360, &mono);
        let win = (FS as f64 * 0.25) as usize * 2;
        let balance: Vec<f64> = out
            .chunks(win)
            .filter(|c| c.len() == win)
            .map(|c| 20.0 * (rms(c, 0) / rms(c, 1).max(1e-9)).log10())
            .collect();
        let max = balance.iter().cloned().fold(f64::MIN, f64::max);
        let min = balance.iter().cloned().fold(f64::MAX, f64::min);
        assert!(
            max > 3.0 && min < -3.0,
            "balance only swung {min:.1}..{max:.1} dB"
        );
        let (first, last) = (balance[0], balance[balance.len() - 1]);
        assert!(
            first.abs() < 8.0 && last.abs() < 8.0 && first * last <= 0.5,
            "no full turn: {first:.1} .. {last:.1} dB"
        );
        let (a, b) = (
            rms(&mono, 0),
            (rms(&out, 0).powi(2) + rms(&out, 1).powi(2)).sqrt() / 2f64.sqrt(),
        );
        assert!((20.0 * (b / a).log10()).abs() < 3.5, "level {a} -> {b}");
    }

    #[test]
    fn live_house_and_dream_add_decaying_tails() {
        for e in [Effect::LiveHouse, Effect::Dream, Effect::AcousticRoom] {
            let mut input = vec![0.0f32; FS as usize * 2 * 2];
            // Broadband impulse (two-sample edge passes the HPF cleanly).
            input[0] = 0.9;
            input[1] = 0.9;
            let out = run(e, &input);
            let win = |from: f64, to: f64| {
                let (a, b) = (
                    (FS as f64 * from) as usize * 2,
                    (FS as f64 * to) as usize * 2,
                );
                rms(&out[a..b], 0)
            };
            let early = win(0.05, 0.25);
            let later = win(0.45, 0.65);
            let late = win(1.4, 1.6);
            assert!(early > 1e-4, "{e:?}: no reverb tail");
            assert!(
                early > later && later > late,
                "{e:?}: tail does not decay: {early} {later} {late}"
            );
        }
    }

    #[test]
    fn exciter_creates_high_harmonics_and_leaves_bass_alone() {
        let hi = tone(3000.0, 1.0, 1.0, 1.0);
        let out = run(Effect::Exciter, &hi);
        let (b2, a2) = (goertzel(&hi, 0, 6000.0), goertzel(&out, 0, 6000.0));
        let (b3, a3) = (goertzel(&hi, 0, 9000.0), goertzel(&out, 0, 9000.0));
        assert!(b2 < 1e-3 && a2 > 0.002, "6 kHz 2nd harmonic {b2} -> {a2}");
        assert!(b3 < 1e-3 && a3 > 0.003, "9 kHz 3rd harmonic {b3} -> {a3}");

        let bass = tone(200.0, 1.0, 1.0, 1.0);
        let out = run(Effect::Exciter, &bass);
        let diff: f64 = bass
            .iter()
            .zip(&out)
            .map(|(a, b)| ((a - b) as f64).abs())
            .sum::<f64>()
            / bass.len() as f64;
        assert!(diff < 0.005, "bass changed by {diff}");
    }

    #[test]
    fn super_bass_generates_punchy_second_harmonic() {
        let sub = tone(60.0, 1.0, 1.0, 1.0);
        let out = run(Effect::SuperBass, &sub);
        let before = goertzel(&sub, 0, 120.0);
        let after = goertzel(&out, 0, 120.0);
        assert!(
            before < 1e-3 && after > 0.01,
            "120 Hz bass harmonic {before} -> {after}"
        );
    }

    #[test]
    fn chorus_keeps_sub_bass_tight() {
        let bass = tone(60.0, 1.0, 1.0, 1.0);
        let out = run(Effect::Chorus, &bass);
        let db = 20.0
            * (rms(&out[out.len() / 2..], 0) / rms(&bass[bass.len() / 2..], 0)).log10();
        assert!(db.abs() < 1.0, "chorus phase-cancelled bass: {db:+.2} dB");
    }

    #[test]
    fn night_listening_compresses_dynamic_range() {
        let quiet = tone(500.0, 1.0, 0.1, 0.1);
        let loud = tone(500.0, 1.0, 1.5, 1.5);
        let q_out = run(Effect::NightListening, &quiet);
        let l_out = run(Effect::NightListening, &loud);
        let in_ratio_db = 20.0
            * (rms(&loud[loud.len() / 2..], 0) / rms(&quiet[quiet.len() / 2..], 0)).log10();
        let out_ratio_db = 20.0
            * (rms(&l_out[l_out.len() / 2..], 0) / rms(&q_out[q_out.len() / 2..], 0)).log10();
        assert!(
            out_ratio_db < in_ratio_db - 4.0,
            "DRC did not compress: {in_ratio_db:.1} dB -> {out_ratio_db:.1} dB"
        );
    }

    #[test]
    fn vintage_radio_cuts_sub_rumble_and_extreme_highs() {
        let sub = tone(45.0, 1.0, 1.0, 1.0);
        let mid = tone(1000.0, 1.0, 1.0, 1.0);
        let hi = tone(12000.0, 1.0, 1.0, 1.0);
        let r_sub = rms(&run(Effect::VintageRadio, &sub)[FS as usize..], 0);
        let r_mid = rms(&run(Effect::VintageRadio, &mid)[FS as usize..], 0);
        let r_hi = rms(&run(Effect::VintageRadio, &hi)[FS as usize..], 0);
        assert!(20.0 * (r_sub / r_mid).log10() < -12.0, "sub not cut");
        assert!(20.0 * (r_hi / r_mid).log10() < -10.0, "highs not rolled off");
    }

    #[test]
    fn switching_effects_resets_state() {
        let mut chain = EffectChain::new(FS);
        chain.set_effect(Effect::LiveHouse);
        let mut loud = tone(440.0, 0.5, 1.0, 1.0);
        chain.process(&mut loud);
        chain.set_effect(Effect::Exciter);
        chain.set_effect(Effect::None);
        let mut silent = vec![0.0f32; 4096];
        chain.process(&mut silent);
        assert!(silent.iter().all(|&s| s == 0.0), "old tail leaked");
    }
}
