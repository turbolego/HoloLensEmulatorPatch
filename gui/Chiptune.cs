using System;
using System.IO;
using System.Media;
using System.Text;

namespace HoloLensEmulatorPatch.Gui
{
    // Original 8-bit style loop (A minor, 140 BPM), synthesised at runtime. No audio assets, no licensing.
    public static class Chiptune
    {
        const int Rate = 22050;
        const double Bpm = 140.0;
        static SoundPlayer player;
        static byte[] wav;
        static bool playing;

        public static bool IsPlaying { get { return playing; } }

        public static void Start()
        {
            if (playing) return;
            if (wav == null) wav = RenderWav();
            if (player != null) player.Dispose();
            player = new SoundPlayer(new MemoryStream(wav));
            try
            {
                player.Load();
            }
            catch (IOException error)
            {
                player.Dispose();
                player = null;
                throw new InvalidOperationException("The generated chiptune could not be loaded.", error);
            }
            player.PlayLooping();
            playing = true;
        }

        public static void Stop()
        {
            if (player == null) return;
            if (playing) player.Stop();
            player.Dispose();
            player = null;
            playing = false;
        }

        static double Midi(int n) { return 440.0 * Math.Pow(2.0, (n - 69) / 12.0); }
        static double Frac(double x) { return x - Math.Floor(x); }
        static double Pulse(double phase, double duty) { return Frac(phase) < duty ? 1.0 : -1.0; }
        static double Tri(double phase) { return 4.0 * Math.Abs(Frac(phase) - 0.5) - 1.0; }

        public static byte[] RenderWav()
        {
            int[] roots = { 45, 41, 48, 43 };                       // A2 F2 C3 G2
            int[][] tones =
            {
                new[] { 57, 60, 64 }, new[] { 53, 57, 60 },
                new[] { 60, 64, 67 }, new[] { 55, 59, 62 }
            };
            int[] arp = { 0, 1, 2, 1 };
            int[][] lead =
            {
                new[] { 76, 0, 72, 76, 81, 0, 76, 72 },
                new[] { 77, 0, 72, 77, 81, 0, 77, 72 },
                new[] { 79, 0, 76, 72, 76, 79, 84, 0 },
                new[] { 74, 0, 79, 74, 71, 0, 74, 79 },
                new[] { 81, 0, 76, 0, 72, 76, 81, 84 },
                new[] { 84, 0, 81, 77, 81, 0, 77, 72 },
                new[] { 79, 76, 72, 76, 79, 84, 79, 76 },
                new[] { 74, 76, 79, 83, 86, 83, 79, 74 }
            };

            int stepSamples = (int)(Rate * 60.0 / Bpm / 4.0);
            double stepLen = (double)stepSamples / Rate;
            int steps = 8 * 16;
            int total = steps * stepSamples;
            short[] pcm = new short[total];
            uint noise = 2463534242u;

            for (int i = 0; i < total; i++)
            {
                noise ^= noise << 13; noise ^= noise >> 17; noise ^= noise << 5;
                double nz = (noise & 0xFFFF) / 32768.0 - 1.0;

                int step = i / stepSamples;
                int bar = step / 16;
                int s16 = step % 16;
                int chord = bar % 4;
                double local = (i % stepSamples) / (double)Rate;
                double pair = (s16 % 2) * stepLen + local;           // time since start of the 8th note
                double mix = 0.0;

                // arpeggio, 12.5% pulse
                int an = tones[chord][arp[s16 % 4]] + 12;
                mix += 0.10 * Pulse(Midi(an) * local, 0.125) * (1.0 - 0.5 * local / stepLen);

                // bass, triangle
                if (pair < 1.8 * stepLen)
                {
                    int bn = roots[chord] + ((s16 % 4 >= 2) ? 12 : 0);
                    mix += 0.28 * Tri(Midi(bn) * pair);
                }

                // lead, 50% pulse
                int ln = lead[bar][s16 / 2];
                if (ln > 0 && pair < 1.85 * stepLen)
                    mix += 0.17 * Pulse(Midi(ln) * pair, 0.5) * (1.0 - 0.6 * pair / (2.0 * stepLen));

                // drums
                if ((s16 == 0 || s16 == 8) && local < 0.12)
                {
                    double ph = 7.5 * (1.0 - Math.Exp(-20.0 * local)) + 45.0 * local;
                    mix += 0.35 * Math.Sin(2.0 * Math.PI * ph) * (1.0 - local / 0.12);
                }
                if ((s16 == 4 || s16 == 12) && local < 0.09)
                    mix += 0.16 * nz * (1.0 - local / 0.09);
                if (s16 % 2 == 0 && local < 0.025)
                    mix += 0.07 * nz * (1.0 - local / 0.025);

                mix *= 0.8;
                if (mix > 1.0) mix = 1.0; else if (mix < -1.0) mix = -1.0;
                pcm[i] = (short)(mix * 30000);
            }

            MemoryStream ms = new MemoryStream();
            BinaryWriter bw = new BinaryWriter(ms);
            int dataLen = total * 2;
            bw.Write(Encoding.ASCII.GetBytes("RIFF")); bw.Write(36 + dataLen);
            bw.Write(Encoding.ASCII.GetBytes("WAVEfmt ")); bw.Write(16);
            bw.Write((short)1); bw.Write((short)1); bw.Write(Rate); bw.Write(Rate * 2);
            bw.Write((short)2); bw.Write((short)16);
            bw.Write(Encoding.ASCII.GetBytes("data")); bw.Write(dataLen);
            for (int i = 0; i < total; i++) bw.Write(pcm[i]);
            bw.Flush();
            return ms.ToArray();
        }
    }
}
