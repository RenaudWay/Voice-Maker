// Voice Maker. Copyright (C) 2026 RenaudWay Corp. Free software under the GNU GPL v3 or later (see LICENSE).
// SPDX-License-Identifier: GPL-3.0-or-later
/* vm-speak: Voice Maker's helper. Uses the eSpeak NG library (linked in) to make a WAV
   and print when each word starts, so the app can show the words in time with the voice.
     vm-speak <data-dir> <voice> <speed> <text-file> <out.wav>
   Prints one line per word: <start ms> <char position, from 1> <length in chars>  */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <espeak-ng/speak_lib.h>

static short *pcm; static size_t n, cap;

static int got(short *wav, int count, espeak_EVENT *ev) {
    if (wav && count > 0) {
        if (n + count > cap) { cap = (n + count) * 2; pcm = realloc(pcm, cap * sizeof(short)); if (!pcm) return 1; }
        memcpy(pcm + n, wav, count * sizeof(short)); n += count;
    }
    for (; ev && ev->type != espeakEVENT_LIST_TERMINATED; ev++)
        if (ev->type == espeakEVENT_WORD) printf("%d %d %d\n", ev->audio_position, ev->text_position, ev->length);
    return 0;
}

static void le(FILE *f, unsigned v, int bytes) { for (int i = 0; i < bytes; i++) fputc((v >> (8 * i)) & 255, f); }

int main(int argc, char **argv) {
    if (argc != 6) { fprintf(stderr, "usage: vm-speak data voice speed textfile out.wav\n"); return 2; }
    FILE *tf = fopen(argv[4], "rb"); if (!tf) { fprintf(stderr, "can't read the line\n"); return 1; }
    fseek(tf, 0, SEEK_END); long len = ftell(tf); fseek(tf, 0, SEEK_SET);
    char *text = calloc(len + 1, 1); fread(text, 1, len, tf); fclose(tf);

    int rate = espeak_Initialize(AUDIO_OUTPUT_SYNCHRONOUS, 0, argv[1], 0);
    if (rate <= 0) { fprintf(stderr, "eSpeak data not found\n"); return 1; }
    if (espeak_SetVoiceByName(argv[2]) != EE_OK) {   /* as the espeak-ng command does: then try it as a language */
        espeak_VOICE v; memset(&v, 0, sizeof v); v.languages = argv[2];
        if (espeak_SetVoiceByProperties(&v) != EE_OK) { fprintf(stderr, "voice not found: %s\n", argv[2]); return 1; }
    }
    espeak_SetParameter(espeakRATE, atoi(argv[3]), 0);
    espeak_SetSynthCallback(got);
    if (espeak_Synth(text, len + 1, 0, POS_CHARACTER, 0, espeakCHARS_UTF8, NULL, NULL) != EE_OK) { fprintf(stderr, "speech failed\n"); return 1; }
    espeak_Synchronize();

    FILE *f = fopen(argv[5], "wb"); if (!f) { fprintf(stderr, "can't write the WAV\n"); return 1; }
    unsigned data = (unsigned)(n * 2);
    fwrite("RIFF", 1, 4, f); le(f, 36 + data, 4); fwrite("WAVEfmt ", 1, 8, f);
    le(f, 16, 4); le(f, 1, 2); le(f, 1, 2); le(f, rate, 4); le(f, rate * 2, 4); le(f, 2, 2); le(f, 16, 2);
    fwrite("data", 1, 4, f); le(f, data, 4); fwrite(pcm, 2, n, f);
    fclose(f); espeak_Terminate();
    return 0;
}
