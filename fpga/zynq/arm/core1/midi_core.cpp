/* midi_core.cpp — el sintetizador del MIDI interno: eleccion de ROM por tamano y SHA-1 (la de Munt), Munt y su parser MIDI.
 * Sin STL ni excepciones; compila para el Cortex-A9 bare-metal y para el PC. */
#include <string.h>
#include "File.h"
#include "ROMInfo.h"
#include "Synth.h"
#include "MidiStreamParser.h"
#include "midi_core.h"

using namespace MT32Emu;

/* TVP.cpp (vibrato) llama a rand(): la de glibc y la de newlib son distintas y el audio no seria el mismo en el PC y en la placa.
 * Una propia (la misma en los dos), que se reinicia al abrir. */
static uint32_t g_rnd = 1;
extern "C" int rand(void) { g_rnd = g_rnd * 1103515245u + 12345u; return (int)((g_rnd >> 16) & 0x7fff); }
extern "C" void srand(unsigned s) { g_rnd = s; }

extern "C" void c1_heap_reset(void);     /* main1.cpp (el heap de operator new es de empuje: se reinicia con el sintetizador cerrado) */

namespace {

class Silencioso : public ReportHandler {
public:
    void printDebug(const char *, va_list) {}
    void showLCDMessage(const char *) {}
};
Silencioso g_rh;

Synth *g_synth = 0;
#ifndef C1_MUNT_GAIN
#define C1_MUNT_GAIN 1.5f      /* ganancia de salida de Munt (y de su reverb) para igualarlo al GM: ver abrir() */
#endif
MidiStreamParserImpl *g_parser = 0;
bool g_banco = false;
/* ganancia de salida de Munt, la directa y la de la reverb por igual. Synth::open fija la de la reverb con opened = false, asi que Analog le aplica
 * SIEMPRE el factor 0,68 de CM-32L (CM32L_REVERB_TO_LA32_ANALOG_OUTPUT_GAIN_FACTOR); despues de abrir, con una ROM de MT-32 ya no: se pone a mano para
 * que k = 1 sea EXACTAMENTE lo que deja open (el banco compara con esa referencia) */
void ganancia(float k)
{
    g_synth->setOutputGain(k);
    g_synth->setReverbOutputGain(g_synth->isMT32ReverbCompatibilityMode() ? k * 0.68f : k);
}

/* Modo banco: cada mensaje se aplica en el acto (playMsgNow / playSysexNow), como el banco de Munt medido en la placa. El modo normal usa la
 * cola de Munt (playMsg / playSysex con DefaultMidiStreamParser), que renderiza al menos 1 muestra entre mensaje y mensaje, como el hardware. */
class ParserAhora : public MidiStreamParser {
public:
    explicit ParserAhora(Synth &s) : synth(s) {}
protected:
    void handleShortMessage(const Bit32u m) { synth.playMsgNow(m); }
    void handleSysex(const Bit8u *s, const Bit32u l) { synth.playSysexNow(s, l); }
    void handleSystemRealtimeMessage(const Bit8u) {}
    void printDebug(const char *) {}
private:
    Synth &synth;
};

MidiStreamParserImpl *nuevo_parser(Synth &s)
{
    if (g_banco) return new ParserAhora(s);
    return new DefaultMidiStreamParser(s);
}

/* preferencia entre las maquinas que Munt conoce: la primera para la que haya ROM de control y PCM */
const char *const ORDEN[] = { "mt32_1_07", "mt32_2_07", "mt32_2_06", "mt32_2_04", "mt32_2_03", "mt32_bluer",
                              "mt32_1_06", "mt32_1_05", "mt32_1_04", "cm32l_1_02", "cm32l_1_00", "cm32ln_1_00", 0 };

struct Cand { const ROMImage *img; bool propia; };      /* propia: imagen fusionada (hay que liberarla; su dato lo reserva Munt con new) */

void copia(char *d, uint32_t cap, const char *s)
{
    uint32_t i = 0;
    if (!cap) return;
    while (s && s[i] && i + 1 < cap) { d[i] = s[i]; i++; }
    d[i] = 0;
}

}

namespace midi {

int abrir(const rom_fichero *f, uint32_t n, char *descr, uint32_t cap_descr, char *maquina, uint32_t cap_maq, int familia, uint32_t *disp)
{
    enum { MAXC = 2 * C1_NROM_MAX };
    ArrayFile *files[C1_NROM_MAX];
    const ROMImage *completa[C1_NROM_MAX];             /* identificado con todas las ROM conocidas */
    const ROMImage *parcial[C1_NROM_MAX];              /* identificado solo con las mitades (_a/_b, _l/_h) */
    Cand ctrl[MAXC], pcm[MAXC];
    uint32_t nc = 0, np = 0, i, j;
    int res = C1_ST_SIN_ROM;
    const ROMInfo *const *parciales = ROMInfo::getPartialROMInfos();

    cerrar();
    c1_heap_reset();
    srand(1);
    if (n > C1_NROM_MAX) n = C1_NROM_MAX;
    for (i = 0; i < n; i++) {
        files[i] = new ArrayFile(f[i].datos, f[i].tam);
        completa[i] = ROMImage::makeROMImage(files[i]);
        parcial[i] = ROMImage::makeROMImage(files[i], parciales);
        const ROMInfo *ri = completa[i]->getROMInfo();
        if (ri && ri->pairType == ROMInfo::Full) {
            if (ri->type == ROMInfo::Control) { ctrl[nc].img = completa[i]; ctrl[nc].propia = false; nc++; }
            else if (ri->type == ROMInfo::PCM) { pcm[np].img = completa[i]; pcm[np].propia = false; np++; }
        }
    }
    /* mitades: cada pareja valida se une en una imagen completa (Munt: _a/_b se entrelazan, _l/_h se concatenan) */
    for (i = 0; i < n; i++) {
        const ROMInfo *a = parcial[i]->getROMInfo();
        if (!a || (a->pairType != ROMInfo::FirstHalf && a->pairType != ROMInfo::Mux0)) continue;   /* cada pareja una sola vez: la mitad baja / par primero */
        for (j = 0; j < n; j++) {
            const ROMInfo *b = parcial[j]->getROMInfo();
            if (i == j || !b || a->pairROMInfo != b) continue;
            const ROMImage *m = ROMImage::mergeROMImages(parcial[i], parcial[j]);
            if (!m) continue;
            const ROMInfo *mi = m->getROMInfo();
            if (mi->type == ROMInfo::Control && nc < MAXC) { ctrl[nc].img = m; ctrl[nc].propia = true; nc++; }
            else if (mi->type == ROMInfo::PCM && np < MAXC) { pcm[np].img = m; pcm[np].propia = true; np++; }
            else ROMImage::freeROMImage(m);
        }
    }

    const ROMImage *c = 0, *p = 0;
    Bit32u nm = 0;
    const MachineConfiguration *const *mc = MachineConfiguration::getAllMachineConfigurations(&nm);
    if (disp) *disp = 0;
    for (int o = 0; ORDEN[o]; o++) {
        const int fam = (ORDEN[o][0] == 'c') ? 1 : 0;      /* 0 = MT-32 ("mt32_*"), 1 = CM-32L ("cm32l_*", "cm32ln_*") */
        for (Bit32u k = 0; k < nm; k++) {
            if (strcmp(mc[k]->getMachineID(), ORDEN[o])) continue;
            Bit32u ni = 0;
            const ROMInfo *const *infos = mc[k]->getCompatibleROMInfos(&ni);
            const ROMImage *cc = 0, *pp = 0;
            for (Bit32u q = 0; q < ni; q++) {
                for (i = 0; i < nc && !cc; i++) if (ctrl[i].img->getROMInfo() == infos[q]) cc = ctrl[i].img;
                for (i = 0; i < np && !pp; i++) if (pcm[i].img->getROMInfo() == infos[q]) pp = pcm[i].img;
            }
            if (!cc || !pp) continue;
            if (disp) *disp |= 1u << fam;                    /* hay una pareja valida de esta familia (aunque no sea la que se abre) */
            if (!c && (familia == 0 || familia == fam + 1)) { c = cc; p = pp; copia(maquina, cap_maq, ORDEN[o]); }
        }
    }
    if (familia == 3) res = C1_ST_ESPERA;                    /* solo analizar: ni se abre ni se reserva */
    else if (c && p) {
        g_synth = new Synth(&g_rh);
        g_synth->selectRendererType(RendererType_BIT16S);      /* el float no cabe en tiempo en el A9 a 667 MHz (medido) */
        if (g_synth->open(*c, *p, DEFAULT_MAX_PARTIALS, AnalogOutputMode_COARSE)) {
            g_parser = nuevo_parser(*g_synth);
            /* 18/11/2026: C1_MUNT_GAIN (x1,5). Con las mismas piezas Munt sale ~6 dB por debajo de TinySoundFont (RMS de 5 piezas de la prueba del MIDI-PAC:
             * de -4,5 a -7,2 dB; con x2 quedaba ~2 dB POR ENCIMA y con picos de -1 dBFS) y en la placa el MT-32 se oia mas bajo que el GM */
            ganancia(g_banco ? 1.0f : C1_MUNT_GAIN);
            copia(descr, cap_descr, c->getROMInfo()->description);
            res = C1_ST_ACTIVO;
        } else {
            delete g_synth; g_synth = 0;
            res = C1_ST_ERROR;
        }
    }
    for (i = 0; i < nc; i++) if (ctrl[i].propia) ROMImage::freeROMImage(ctrl[i].img);   /* Munt ya ha copiado las ROM: las imagenes sobran */
    for (i = 0; i < np; i++) if (pcm[i].propia) ROMImage::freeROMImage(pcm[i].img);
    for (i = 0; i < n; i++) { ROMImage::freeROMImage(completa[i]); ROMImage::freeROMImage(parcial[i]); delete files[i]; }
    return res;
}

void cerrar(void)
{
    if (g_parser) { delete g_parser; g_parser = 0; }
    if (g_synth) { g_synth->close(); delete g_synth; g_synth = 0; }
}

bool abierto(void) { return g_synth != 0; }

void alimenta(const uint8_t *b, uint32_t n) { if (g_parser) g_parser->parseStream(b, n); }

void reset_midi(void)
{
    static const uint8_t reset[] = { 0xF0, 0x41, 0x10, 0x16, 0x12, 0x7F, 0x00, 0x00, 0x00, 0x01, 0xF7 };   /* "all parameters reset": direccion 7F 00 00, dato 00, checksum 01 (128 - 0x7F) */
    if (!g_parser) return;
    for (uint8_t ch = 0; ch < 16; ch++) {                    /* all sound off (CC 120) y reset all controllers (CC 121) en cada canal */
        uint8_t m[6] = { (uint8_t)(0xB0 | ch), 120, 0, (uint8_t)(0xB0 | ch), 121, 0 };
        g_parser->parseStream(m, 6);
    }
    g_parser->parseStream(reset, sizeof reset);
}

void modo_banco(bool si)
{
    g_banco = si;
    if (g_synth) { delete g_parser; g_parser = nuevo_parser(*g_synth); }
    if (g_synth) ganancia(si ? 1.0f : C1_MUNT_GAIN);   /* el banco compara con la referencia de Munt a ganancia 1 */
}

void render(int16_t *lr, uint32_t tramas)
{
    if (g_synth) g_synth->render(lr, tramas); else memset(lr, 0, tramas * 4u);
}

uint32_t parciales(void)
{
    PartialState ps[DEFAULT_MAX_PARTIALS];
    uint32_t k = 0;
    if (!g_synth) return 0;
    g_synth->getPartialStates(ps);
    for (uint32_t i = 0; i < DEFAULT_MAX_PARTIALS; i++) if (ps[i] != PartialState_INACTIVE) k++;
    return k;
}

}
