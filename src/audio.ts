// Sound through Web Audio: started on the first input, muted with M.
import { tune } from './config';
import { audioContext } from './hook';

let audio: { ac: AudioContext; out: GainNode } | null = null;
let muted = false;

export function startAudio(): void {
  if (!audio) {
    const ac = audioContext();
    const out = ac.createGain(); out.gain.value = muted ? 0 : tune.volume;
    out.connect(ac.destination); audio = { ac, out };
  }
  if (audio.ac.state === 'suspended') audio.ac.resume();
}

export function toggleMuted(): void { setMuted(!muted); }

export function setMuted(m: boolean): void {
  muted = m;
  if (audio) audio.out.gain.value = m ? 0 : tune.volume;
}
addEventListener('tune', () => setMuted(muted));

export function tone(freq: number, dur: number, type: OscillatorType = 'square', vol = 0.2): void {
  if (!audio || muted) return;
  const t = audio.ac.currentTime, o = audio.ac.createOscillator(), g = audio.ac.createGain();
  o.type = type; o.frequency.value = freq;
  g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.001, t + dur);
  o.connect(g).connect(audio.out); o.start(t); o.stop(t + dur);
}

export const toneTick = (): void => tone(660, 0.04, 'square', 0.08);
export const toneOpen = (): void => { tone(523, 0.12, 'triangle', 0.16); setTimeout(() => tone(784, 0.2, 'triangle', 0.14), 110); };
export const toneSale = (): void => { tone(880, 0.05, 'square', 0.12); setTimeout(() => tone(1320, 0.07, 'square', 0.09), 55); };
export const toneGoal = (): void => { [660, 880, 1100].forEach((f, i) => setTimeout(() => tone(f, 0.16, 'triangle', 0.16), i * 110)); };
export const toneBad = (): void => tone(180, 0.18, 'sawtooth', 0.12);
export const toneWarm = (): void => { tone(440, 0.14, 'triangle', 0.14); setTimeout(() => tone(554, 0.22, 'triangle', 0.12), 130); };
