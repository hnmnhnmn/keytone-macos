using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using NAudio.CoreAudioApi;
using NAudio.CoreAudioApi.Interfaces;
using NAudio.Wave;

namespace Keytone
{
    /// Port of SoundEngine.swift. A bank is 16 slices of 100 ms:
    /// 0-7 normal keys, 8-11 releases, 12-13 wide keys, 14-15 space.
    public sealed class SoundEngine : ISampleProvider, IMMNotificationClient
    {
        public const int Rate = 44100;
        public WaveFormat WaveFormat { get; } = WaveFormat.CreateIeeeFloatWaveFormat(Rate, 2);

        private sealed class Voice { public float[] Data; public double Pos, End, Speed; public float Left, Right; }
        private sealed class Sample { public float[] Data; public float Gain; }

        public bool Offline;  // Self test: never start the real output.
        private readonly object gate = new object();
        private readonly BlockingCollection<Action> work = new BlockingCollection<Action>();
        private readonly Random random = new Random();
        private static readonly double Tick = 1.0 / Stopwatch.Frequency;
        private static double Now => Stopwatch.GetTimestamp() * Tick;

        // Guarded by `gate`.
        private readonly List<Voice> pending = new List<Voice>();
        private float volume = 0.74f, loopVolume = 0.5f;
        private Sample sample;
        private string bank = "", loopId = "";
        private float[] nextLoop;
        private bool loopAlways, loopOn = true, touched, running;
        private double lastPlay = -1e9, retryAt = -1e9;

        // Worker thread only.
        private readonly Dictionary<string, Sample> samples = new Dictionary<string, Sample>();
        private string loadedLoop = "";
        private WasapiOut output;
        private MMDeviceEnumerator devices;

        // Audio thread only.
        private readonly List<Voice> voices = new List<Voice>(64);
        private float envelope, loopGain;
        private float[] loop;
        private int loopPos;
        private long quiet = long.MaxValue / 2;  // Frames since the last key.

        public SoundEngine(bool offline = false)
        {
            Offline = offline;
            var t = new Thread(Work) { IsBackground = true, Name = "audio setup", Priority = ThreadPriority.AboveNormal };
            t.SetApartmentState(ApartmentState.MTA);
            t.Start();
        }

        private void Work()
        {
            if (!Offline) Try(() => { devices = new MMDeviceEnumerator(); devices.RegisterEndpointNotificationCallback(this); });
            while (true)
            {
                if (work.TryTake(out var job, 10_000)) { Try(job); continue; }
                // An open audio stream keeps the computer awake, so close it when nobody is typing.
                bool stop;
                lock (gate) stop = running && !Constant && Now - lastPlay > 30;
                if (stop) Try(Stop);
                lock (gate) stop = Constant && !running;
                if (stop) Try(Start);
            }
        }

        private static void Try(Action job)
        {
            try { job(); } catch (Exception e) { Trace.WriteLine("Keytone: " + e); }
        }

        private void Sync(Action job)
        {
            using (var done = new ManualResetEventSlim())
            {
                work.Add(() => { try { job(); } finally { done.Set(); } });
                done.Wait();
            }
        }

        private bool Constant => nextLoop != null && loopAlways && loopOn && loopVolume > 0;
        public bool IsRunning { get { lock (gate) return running; } }
        public bool IsDrained { get { lock (gate) return pending.Count == 0; } }

        public void SetVolume(float v) { lock (gate) volume = v; }

        public void Select(string id)
        {
            lock (gate) bank = id;
            work.Add(() =>
            {
                var s = Load(id);
                lock (gate) if (bank == id) sample = s;
            });
        }

        public bool SelectNow(string id)
        {
            Select(id);
            var ok = false;
            Sync(() => ok = samples.ContainsKey(id));
            return ok;
        }

        /// Background sound under the typing. Empty id: none. `always` keeps it on, otherwise it follows the keys.
        public void SetAmbience(string id, float volume, bool always, bool on)
        {
            lock (gate) { loopVolume = volume; loopAlways = always; loopOn = on; loopId = id; }
            work.Add(() =>
            {
                lock (gate) if (loopId != id) return;
                if (loadedLoop != id)
                {
                    loadedLoop = id;
                    float[] next = null;
                    var a = Catalog.Loops.FirstOrDefault(x => x.id == id);
                    if (a != null) Try(() => next = LoadLoop(a));
                    lock (gate) nextLoop = next;
                }
                bool start;
                lock (gate) start = Constant;
                if (start) Start();
            });
        }

        public bool SetAmbienceNow(string id)
        {
            SetAmbience(id, 1, false, true);
            Sync(() => { });
            lock (gate) return nextLoop != null;
        }

        /// Let the background sound play for a moment, as if a key was pressed.
        public void Touch()
        {
            bool wake;
            lock (gate)
            {
                if (!loopOn || loopId == "" || loopVolume <= 0) return;
                touched = true;
                lastPlay = Now;
                wake = !running && Now > retryAt;
            }
            if (wake) work.Add(Start);
        }

        public void Play(Key key, bool up = false)
        {
            if (!up) Touch();
            bool wake;
            lock (gate)
            {
                if (volume <= 0 || sample == null || pending.Count >= 32) return;
                pending.Add(MakeVoice(key, up));
                lastPlay = Now;
                wake = !running && Now > retryAt;
            }
            if (wake) work.Add(Start);
        }

        private double Between(double a, double b) => a + (b - a) * random.NextDouble();

        private Voice MakeVoice(Key key, bool up)
        {
            var index = up ? 8 + (key.Hash + random.Next(4)) % 4
                : key.Space ? 14 + random.Next(2)
                : key.Wide ? 12 + random.Next(2)
                : (key.Hash + random.Next(3)) % 8;
            var speed = (key.Space ? 0.9 : key.Wide ? 0.952 : 1) + (key.Hash % 19 - 9) * 0.004 + Between(-0.022, 0.022) + (up ? 0.065 : 0);
            var gain = sample.Gain * (up ? 0.32 : key.Space ? 1.06 : 0.9) * Between(0.94, 1.05);
            var angle = (key.Pan + 1) * Math.PI / 4;
            var start = index * 0.1 * Rate;
            return new Voice
            {
                Data = sample.Data, Pos = start, End = Math.Min(start + 0.096 * Rate, sample.Data.Length - 1), Speed = speed,
                Left = (float)(gain * Math.Cos(angle)), Right = (float)(gain * Math.Sin(angle)),
            };
        }

        private void Start()
        {
            if (Offline || output != null) return;
            WasapiOut o = null;
            try
            {
                o = new WasapiOut(devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Console), AudioClientShareMode.Shared, true, 20);
                var made = o;
                o.PlaybackStopped += (s, e) => work.Add(() => Lost(made));
                o.Init(this);
                o.Play();
                output = o;
                lock (gate) running = true;
            }
            catch (Exception e)
            {
                // No speakers, or they are busy. Try again with a later key.
                Trace.WriteLine("Keytone: audio failed to start: " + e.Message);
                o?.Dispose();
                lock (gate) { running = false; pending.Clear(); retryAt = Now + 1; }
            }
        }

        private void Stop()
        {
            var o = output;
            output = null;
            lock (gate) running = false;
            o?.Dispose();
        }

        /// The device went away. A stop that this class asked for has already cleared `output`.
        private void Lost(WasapiOut o)
        {
            if (output == o) Restart();
        }

        private void Restart()
        {
            Stop();
            bool again;
            lock (gate) again = Constant || Now - lastPlay < 5;
            if (again) Start();
        }

        // Headphones plugged in, another output chosen, ...
        public void OnDefaultDeviceChanged(DataFlow flow, Role role, string id)
        {
            if (flow == DataFlow.Render && role == Role.Console) work.Add(Restart);
        }
        public void OnDeviceStateChanged(string id, DeviceState state) { }
        public void OnDeviceAdded(string id) { }
        public void OnDeviceRemoved(string id) { }
        public void OnPropertyValueChanged(string id, PropertyKey key) { }

        private Sample Load(string id)
        {
            if (samples.TryGetValue(id, out var hit)) return hit;
            using (var file = new WaveFileReader(Path.Combine(Catalog.Folder, "audio", id + ".wav")))
            {
                if (file.WaveFormat.SampleRate != Rate || file.WaveFormat.Channels != 1) throw new InvalidDataException(id);
                var data = new float[file.SampleCount];
                file.ToSampleProvider().Read(data, 0, data.Length);
                return samples[id] = new Sample { Data = data, Gain = Catalog.Shared.banks[id].gain };
            }
        }

        private static float[] LoadLoop(Ambience a)
        {
            using (var file = new MediaFoundationReader(Path.Combine(Catalog.Folder, "ambience", a.id + ".m4a")))
            {
                if (file.WaveFormat.SampleRate != Rate || file.WaveFormat.Channels != 2) throw new InvalidDataException(a.id);
                var from = file.ToSampleProvider();
                var skip = new float[(int)(a.start * Rate) * 2];
                var data = new float[(int)(a.seconds * Rate) * 2];
                foreach (var part in new[] { skip, data })
                    for (int done = 0, n; done < part.Length; done += n)
                        if ((n = from.Read(part, done, part.Length - done)) == 0) throw new EndOfStreamException(a.id);
                return data;
            }
        }

        public int Read(float[] buffer, int offset, int count)
        {
            float volume, target;
            bool always;
            lock (gate)
            {
                foreach (var v in pending) if (voices.Count < 64) voices.Add(v);
                pending.Clear();
                volume = this.volume;
                if (touched) { quiet = 0; touched = false; }
                target = loopOn ? loopVolume : 0;
                always = loopAlways;
                if (loop != nextLoop)
                {
                    // Fade out before switching to another loop.
                    if (loop == null || loopGain < 0.001f) { loop = nextLoop; loopPos = 0; loopGain = 0; } else target = 0;
                }
            }
            Array.Clear(buffer, offset, count);
            var last = offset + count;
            foreach (var v in voices)
                for (var i = offset; i < last && v.Pos < v.End; i += 2)
                {
                    var n = (int)v.Pos;
                    var x = v.Data[n] + (v.Data[n + 1] - v.Data[n]) * (float)(v.Pos - n);
                    buffer[i] += x * v.Left;
                    buffer[i + 1] += x * v.Right;
                    v.Pos += v.Speed;
                }
            voices.RemoveAll(v => v.Pos >= v.End);

            // Compressor like the web version: -8 dB threshold, 6:1, 2 ms attack, 80 ms release.
            const float threshold = 0.398f, makeup = 1.5f;
            for (var i = offset; i < last; i += 2)
            {
                float l = buffer[i] * volume, r = buffer[i + 1] * volume, peak = Math.Max(Math.Abs(l), Math.Abs(r));
                envelope += (peak - envelope) * (peak > envelope ? 0.0113f : 0.000283f);
                var gain = makeup * (envelope > threshold ? (float)Math.Pow(envelope / threshold, -5.0 / 6) : 1);
                buffer[i] = Clamp(l * gain);
                buffer[i + 1] = Clamp(r * gain);
            }
            RenderLoop(buffer, offset, last, target, always);
            return count;
        }

        /// Fades in with the first key and out again five seconds after the last one.
        private void RenderLoop(float[] buffer, int offset, int last, float wanted, bool always)
        {
            if (quiet < long.MaxValue / 2) quiet += (last - offset) / 2;
            if (loop == null) return;
            var target = always || quiet < 5 * Rate ? wanted : 0;
            if (target == 0 && loopGain < 0.0005f) { loopGain = 0; return; }
            var step = target > loopGain ? 0.000065f : wanted == 0 ? 0.0002f : 0.000025f;
            for (var i = offset; i < last; i += 2)
            {
                loopGain += (target - loopGain) * step;
                buffer[i] = Clamp(buffer[i] + loop[loopPos] * loopGain * 2);
                buffer[i + 1] = Clamp(buffer[i + 1] + loop[loopPos + 1] * loopGain * 2);
                loopPos += 2;
                if (loopPos == loop.Length) loopPos = 0;
            }
        }

        private static float Clamp(float x) => x > 1 ? 1 : x < -1 ? -1 : x;
    }
}
