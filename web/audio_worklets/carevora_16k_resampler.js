/**
 * CAREVORA Phase V3.1 Controlled AudioWorklet Processor
 * ====================================================
 * Replaces deprecated ScriptProcessorNode box-averaging in Web Audio capture
 * with a 63-tap linear-phase Hamming-windowed sinc low-pass FIR filter
 * (cutoff fc = 7200 Hz for 16 kHz Nyquist at 8000 Hz) + linear interpolation.
 *
 * Emits monotonically sequenced Int16Array 16 kHz mono PCM chunks and supports
 * explicit `{ type: 'flush' }` tail emission prior to stopping capture.
 * Does NOT by itself guarantee higher emotion accuracy.
 */
class CarevoraAntiAliased16kProcessor extends AudioWorkletProcessor {
  constructor(options) {
    super();
    const opts = (options && options.processorOptions) || {};
    this.inputSr = opts.inputSampleRate || (typeof sampleRate !== 'undefined' ? sampleRate : 48000);
    this.targetSr = opts.targetSampleRate || 16000;
    this.ratio = this.inputSr / this.targetSr;
    this.numTaps = opts.numTaps || 63;
    this.halfTaps = (this.numTaps - 1) >> 1;
    this.coeffs = this._designHammingLowPass(this.inputSr, this.targetSr * 0.45, this.numTaps);
    this.history = new Float32Array(this.numTaps + 4096);
    // Symmetric zero-padding on left edge so output sample k=0 aligns with input index 0
    this.histLen = this.halfTaps;
    this.droppedInputSamples = 0;
    this.totalInputSamples = 0;
    this.outIndex = 0;
    this.outBatch = [];
    this.batchSize = opts.batchSize || 800; // 50 ms batches at 16 kHz
    this.seq = 0;
    this.stopped = false;

    if (this.port) {
      this.port.onmessage = (event) => {
        const msg = event && event.data;
        if (!msg || typeof msg !== 'object') return;
        if (msg.type === 'flush') {
          this._flushTail();
          this._emitBatch('flushed', msg.flushId);
        } else if (msg.type === 'stop') {
          this._flushTail();
          this._emitBatch('flushed', msg.flushId);
          this.stopped = true;
        }
      };
    }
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

  _sampleAt(idx) {
    return (idx >= 0 && idx < this.histLen) ? this.history[idx] : 0.0;
  }

  _filterAt(centerIdx) {
    let acc = 0.0;
    const start = centerIdx - this.halfTaps;
    if (start >= 0 && start + this.numTaps <= this.histLen) {
      for (let k = 0; k < this.numTaps; k++) {
        acc += this.history[start + k] * this.coeffs[k];
      }
      return acc;
    }
    for (let k = 0; k < this.numTaps; k++) {
      acc += this._sampleAt(start + k) * this.coeffs[k];
    }
    return acc;
  }

  _emitSampleAt(centerPos) {
    const i0 = Math.floor(centerPos);
    const frac = centerPos - i0;
    const y0 = this._filterAt(i0);
    const y1 = frac > 1e-6 ? this._filterAt(i0 + 1) : y0;
    const y = y0 + frac * (y1 - y0);
    const pcm = Math.max(-32768, Math.min(32767, Math.round(Math.max(-1.0, Math.min(1.0, y)) * 32767.0)));
    this.outBatch.push(pcm);
  }

  _flushTail() {
    if (this.stopped) return;
    const expectedOut = Math.round((this.totalInputSamples * this.targetSr) / this.inputSr);
    while (this.outIndex < expectedOut) {
      const globalInputPos = (this.outIndex * this.inputSr) / this.targetSr;
      const centerPos = this.halfTaps + globalInputPos - this.droppedInputSamples;
      this._emitSampleAt(centerPos);
      this.outIndex++;
    }
  }

  _emitBatch(typeName, flushId) {
    if (!this.port) return;
    if (this.outBatch.length === 0 && typeName !== 'flushed') return;
    const payload = new Int16Array(this.outBatch);
    const seqNum = this.seq++;
    this.outBatch = [];
    if (payload.buffer) {
      const msg = {
        type: typeName,
        seq: seqNum,
        samples: payload,
        sampleRate: this.targetSr,
        totalInputSamples: this.totalInputSamples,
        totalEmitted: this.outIndex,
      };
      if (flushId !== undefined) {
        msg.flushId = flushId;
      }
      this.port.postMessage(msg, [payload.buffer]);
    }
  }

  process(inputs) {
    if (this.stopped) return false;
    const input = inputs[0];
    if (!input || input.length === 0 || !input[0]) return true;
    const ch0 = input[0];

    if (this.histLen + ch0.length > this.history.length) {
      const nextGlobalPos = (this.outIndex * this.inputSr) / this.targetSr;
      const minNeededIdx = Math.max(
        0,
        Math.floor(this.halfTaps + nextGlobalPos - this.droppedInputSamples) - this.halfTaps - 4
      );
      const dropCount = Math.min(minNeededIdx, Math.max(0, this.histLen - this.numTaps));
      if (dropCount > 0) {
        this.history.copyWithin(0, dropCount, this.histLen);
        this.histLen -= dropCount;
        this.droppedInputSamples += dropCount;
      }
      if (this.histLen + ch0.length > this.history.length) {
        const grown = new Float32Array(this.histLen + ch0.length + this.numTaps + 1024);
        grown.set(this.history.subarray(0, this.histLen), 0);
        this.history = grown;
      }
    }

    this.history.set(ch0, this.histLen);
    this.histLen += ch0.length;
    this.totalInputSamples += ch0.length;

    while (true) {
      const globalInputPos = (this.outIndex * this.inputSr) / this.targetSr;
      if (globalInputPos >= this.totalInputSamples) break;
      const centerPos = this.halfTaps + globalInputPos - this.droppedInputSamples;
      const i0 = Math.floor(centerPos);
      const frac = centerPos - i0;
      const rightMost = (frac > 1e-6 ? i0 + 1 : i0) + this.halfTaps;
      if (rightMost >= this.histLen) break;
      this._emitSampleAt(centerPos);
      this.outIndex++;
    }

    if (this.outBatch.length >= this.batchSize) {
      this._emitBatch('pcm16');
    }
    return true;
  }
}

if (typeof registerProcessor === 'function') {
  registerProcessor('carevora-antialiased-16k-processor', CarevoraAntiAliased16kProcessor);
}
if (typeof module !== 'undefined' && module.exports) {
  module.exports = { CarevoraAntiAliased16kProcessor };
}
