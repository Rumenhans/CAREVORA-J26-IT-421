/**
 * EXPERIMENTAL SPECIFICATION ONLY (Phase V2 - Not Wired to Production Flutter)
 * ============================================================================
 * CarevoraAntiAliased16kProcessor (AudioWorkletProcessor)
 *
 * Replaces deprecated ScriptProcessorNode + box-averaging in Web Audio capture
 * with a linear-phase Hamming-windowed sinc low-pass FIR filter (fc = 7200 Hz
 * for 16 kHz target Nyquist at 8000 Hz) followed by decimation / linear phase
 * interpolation for non-integer ratios (e.g. 44.1 kHz -> 16 kHz).
 *
 * Avoids out-of-band spectral folding (> 8 kHz sibilants, room fan harmonics,
 * electrical whine) into MFCC & spectral contrast bands during browser capture.
 */
class CarevoraAntiAliased16kProcessor extends AudioWorkletProcessor {
  constructor(options) {
    super();
    const opts = (options && options.processorOptions) || {};
    this.inputSr = opts.inputSampleRate || sampleRate || 48000;
    this.targetSr = opts.targetSampleRate || 16000;
    this.ratio = this.inputSr / this.targetSr;
    this.numTaps = opts.numTaps || 63; // Odd symmetric linear-phase FIR
    this.halfTaps = (this.numTaps - 1) >> 1;
    this.coeffs = this._designHammingLowPass(this.inputSr, this.targetSr * 0.45, this.numTaps);
    this.history = new Float32Array(this.numTaps + 4096);
    this.histLen = 0;
    this.readCursor = this.halfTaps;
    this.outBatch = [];
    this.batchSize = opts.batchSize || 1600; // 100 ms chunks at 16 kHz
  }

  _designHammingLowPass(sr, cutoffHz, taps) {
    const fc = cutoffHz / sr;
    const mid = (taps - 1) / 2;
    const h = new Float32Array(taps);
    let sum = 0.0;
    for (let n = 0; n < taps; n++) {
      const m = n - mid;
      const sinc = Math.abs(m) < 1e-8 ? 2.0 * fc : Math.sin(2.0 * Math.PI * fc * m) / (Math.PI * m);
      const win = 0.54 - 0.46 * Math.cos((2.0 * Math.PI * n) / (taps - 1));
      h[n] = sinc * win;
      sum += h[n];
    }
    for (let n = 0; n < taps; n++) h[n] /= sum;
    return h;
  }

  _filterAt(centerIdx) {
    let acc = 0.0;
    const start = centerIdx - this.halfTaps;
    for (let k = 0; k < this.numTaps; k++) {
      acc += this.history[start + k] * this.coeffs[k];
    }
    return acc;
  }

  process(inputs) {
    const input = inputs[0];
    if (!input || input.length === 0 || !input[0]) return true;
    const ch0 = input[0];

    if (this.histLen + ch0.length > this.history.length) {
      const keep = Math.max(0, this.histLen - Math.floor(this.readCursor) + this.halfTaps + 4);
      const copyStart = this.histLen - keep;
      this.history.copyWithin(0, copyStart, this.histLen);
      this.readCursor -= copyStart;
      this.histLen = keep;
    }

    this.history.set(ch0, this.histLen);
    this.histLen += ch0.length;

    while (this.readCursor + this.halfTaps + 1 < this.histLen) {
      const i0 = Math.floor(this.readCursor);
      const frac = this.readCursor - i0;
      const y0 = this._filterAt(i0);
      const y1 = frac > 1e-6 ? this._filterAt(i0 + 1) : y0;
      const y = y0 + frac * (y1 - y0);
      const pcm = Math.max(-32768, Math.min(32767, Math.round(Math.max(-1.0, Math.min(1.0, y)) * 32767.0)));
      this.outBatch.push(pcm);
      this.readCursor += this.ratio;
    }

    if (this.outBatch.length >= this.batchSize) {
      const payload = new Int16Array(this.outBatch);
      this.port.postMessage({ type: 'pcm16', samples: payload, sampleRate: this.targetSr }, [payload.buffer]);
      this.outBatch = [];
    }
    return true;
  }
}

registerProcessor('carevora-antialiased-16k-processor', CarevoraAntiAliased16kProcessor);
