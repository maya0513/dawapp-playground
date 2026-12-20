/* Minimal VST3 host, written from the VST3 specification
 * (pluginterfaces 3.8.1, MIT since SDK 3.8). The ABI
 * declarations below are our own minimal transcription of
 * the parts a headless offline host needs; layouts and
 * interface ids were checked against the official headers
 * (fetched by `just fetch-plugin` into .sdk/, not built).
 * The SDK itself is not linked: the pure program part is
 * ours, as with the CLAP host.
 *
 * No GUI, no scanning, no real-time thread: one instance,
 * opened by path, processed offline. That is the whole
 * experiment. The point is whether the format-neutral
 * abstraction in mooncakes/plugin, which CLAP fits
 * directly, also fits VST3: processor/controller split,
 * two state streams, normalized parameters with no
 * published plain range, and the Linux IRunLoop obligation
 * even without a GUI.
 *
 * Threading: everything runs on the calling thread. Host
 * callbacks (component handler, run loop registrations)
 * record requests instead of acting on them re-entrantly;
 * registered file descriptors and timers are pumped
 * between operations and between render blocks.
 */

#include "daw_vst3.h"

#include <dlfcn.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

#include <map>
#include <string>
#include <vector>

/* ---- VST3 ABI (minimal transcription) ---- */

namespace vst3 {

typedef int32_t tresult;
typedef uint8_t TBool;
typedef char char8;
typedef char16_t char16;
typedef char16 TChar;
typedef TChar String128[128];
typedef const char8 *FIDString;
typedef char TUID[16];
typedef uint32_t ParamID;
typedef double ParamValue;
typedef int32_t UnitID;
typedef uint64_t SpeakerArrangement;

/* Result codes on Linux, where COM_COMPATIBLE is 0: small
 * integers, not the Windows HRESULT values. Returning the
 * HRESULT forms from host callbacks is a real incompatibility
 * a plug-in can trip on. */
const tresult kNoInterface = -1;
const tresult kResultOk = 0;
const tresult kResultFalse = 1;
const tresult kInvalidArgument = 2;
const tresult kNotImplemented = 3;
const tresult kInternalError = 4;

struct FUnknown {
  virtual tresult queryInterface(const TUID iid, void **obj) = 0;
  virtual uint32_t addRef() = 0;
  virtual uint32_t release() = 0;
  /* No virtual destructor: the SDK interface has none, and
   * the vtable layout must match. Host objects below are
   * never deleted through an interface pointer. */
};

/* Interface ids as the 16 TUID bytes (big-endian per long,
 * the non-COM layout Linux uses). */
struct Iid {
  unsigned char bytes[16];
};

inline Iid iid_of(uint32_t l1, uint32_t l2, uint32_t l3, uint32_t l4) {
  Iid iid;
  uint32_t longs[4] = {l1, l2, l3, l4};
  for (int i = 0; i < 4; i++) {
    iid.bytes[i * 4 + 0] = (unsigned char)(longs[i] >> 24);
    iid.bytes[i * 4 + 1] = (unsigned char)(longs[i] >> 16);
    iid.bytes[i * 4 + 2] = (unsigned char)(longs[i] >> 8);
    iid.bytes[i * 4 + 3] = (unsigned char)(longs[i]);
  }
  return iid;
}

inline bool iid_equal(const TUID a, const Iid &b) {
  return memcmp(a, b.bytes, 16) == 0;
}

inline const Iid &iid_funknown() {
  static Iid iid = iid_of(0x00000000, 0x00000000, 0xC0000000, 0x00000046);
  return iid;
}
inline const Iid &iid_ipluginbase() {
  static Iid iid = iid_of(0x22888DDB, 0x156E45AE, 0x8358B348, 0x08190625);
  return iid;
}
inline const Iid &iid_ipluginfactory() {
  static Iid iid = iid_of(0x7A4D811C, 0x52114A1F, 0xAED9D2EE, 0x0B43BF9F);
  return iid;
}
inline const Iid &iid_ipluginfactory2() {
  static Iid iid = iid_of(0x0007B650, 0xF24B4C0B, 0xA464EDB9, 0xF00B2ABB);
  return iid;
}
inline const Iid &iid_ipluginfactory3() {
  static Iid iid = iid_of(0x4555A2AB, 0xC1234E57, 0x9B122910, 0x36878931);
  return iid;
}
inline const Iid &iid_ibstream() {
  static Iid iid = iid_of(0xC3BF6EA2, 0x30994752, 0x9B6BF990, 0x1EE33E9B);
  return iid;
}
inline const Iid &iid_icomponent() {
  static Iid iid = iid_of(0xE831FF31, 0xF2D54301, 0x928EBBEE, 0x25697802);
  return iid;
}
inline const Iid &iid_iaudioprocessor() {
  static Iid iid = iid_of(0x42043F99, 0xB7DA453C, 0xA569E79D, 0x9AAEC33D);
  return iid;
}
inline const Iid &iid_ieditcontroller() {
  static Iid iid = iid_of(0xDCD7BBE3, 0x7742448D, 0xA874AACC, 0x979C759E);
  return iid;
}
inline const Iid &iid_icomponenthandler() {
  static Iid iid = iid_of(0x93A0BEA3, 0x0BD045DB, 0x8E890B0C, 0xC1E46AC6);
  return iid;
}
inline const Iid &iid_iparamvaluequeue() {
  static Iid iid = iid_of(0x01263A18, 0xED074F6F, 0x98C9D356, 0x4686F9BA);
  return iid;
}
inline const Iid &iid_iparameterchanges() {
  static Iid iid = iid_of(0xA4779663, 0x0BB64A56, 0xB44384A8, 0x466FEB9D);
  return iid;
}
inline const Iid &iid_ieventlist() {
  static Iid iid = iid_of(0x3A2C4214, 0x346349FE, 0xB2C4F397, 0xB9695A44);
  return iid;
}
inline const Iid &iid_ihostapplication() {
  static Iid iid = iid_of(0x58E595CC, 0xDB2D4969, 0x8B6AAF8C, 0x36A664E5);
  return iid;
}
inline const Iid &iid_imessage() {
  static Iid iid = iid_of(0x936F033B, 0xC6C047DB, 0xBB0882F8, 0x13C1E613);
  return iid;
}
inline const Iid &iid_iattributelist() {
  static Iid iid = iid_of(0x1E5F0AEB, 0xCC7F4533, 0xA2544011, 0x38AD5EE4);
  return iid;
}
inline const Iid &iid_iconnectionpoint() {
  static Iid iid = iid_of(0x70A4156F, 0x6E6E4026, 0x989148BF, 0xAA60D8D1);
  return iid;
}
inline const Iid &iid_irunloop() {
  static Iid iid = iid_of(0x18C35366, 0x97764F1A, 0x9C5B8385, 0x7A871389);
  return iid;
}
inline const Iid &iid_ieventhandler() {
  static Iid iid = iid_of(0x561E65C9, 0x13A0496F, 0x813A2C35, 0x654D7983);
  return iid;
}
inline const Iid &iid_itimerhandler() {
  static Iid iid = iid_of(0x10BDD94F, 0x41424774, 0x821FAD8F, 0xECA72CA9);
  return iid;
}

template <typename T>
T *query(FUnknown *unknown, const Iid &iid) {
  if (!unknown) return nullptr;
  void *obj = nullptr;
  if (unknown->queryInterface((const char *)iid.bytes, &obj) != kResultOk)
    return nullptr;
  return static_cast<T *>(obj);
}

struct PFactoryInfo {
  char8 vendor[64];
  char8 url[256];
  char8 email[128];
  int32_t flags;
};

struct PClassInfo {
  TUID cid;
  int32_t cardinality;
  char8 category[32];
  char8 name[64];
};

struct PClassInfo2 {
  TUID cid;
  int32_t cardinality;
  char8 category[32];
  char8 name[64];
  uint32_t classFlags;
  char8 subCategories[128];
  char8 vendor[64];
  char8 version[64];
  char8 sdkVersion[64];
};

struct IPluginFactory : FUnknown {
  virtual tresult getFactoryInfo(PFactoryInfo *info) = 0;
  virtual int32_t countClasses() = 0;
  virtual tresult getClassInfo(int32_t index, PClassInfo *info) = 0;
  virtual tresult createInstance(FIDString cid, FIDString iid, void **obj) = 0;
};

struct IPluginFactory2 : IPluginFactory {
  virtual tresult getClassInfo2(int32_t index, PClassInfo2 *info) = 0;
};

struct IPluginFactory3 : IPluginFactory2 {
  virtual tresult getClassInfoUnicode(int32_t index, void *info) = 0;
  virtual tresult setHostContext(FUnknown *context) = 0;
};

struct IPluginBase : FUnknown {
  virtual tresult initialize(FUnknown *context) = 0;
  virtual tresult terminate() = 0;
};

struct IBStream : FUnknown {
  virtual tresult read(void *buffer, int32_t numBytes,
                       int32_t *numBytesRead) = 0;
  virtual tresult write(void *buffer, int32_t numBytes,
                        int32_t *numBytesWritten) = 0;
  virtual tresult seek(int64_t pos, int32_t mode, int64_t *result) = 0;
  virtual tresult tell(int64_t *pos) = 0;
};

enum MediaType { kAudio = 0, kEvent = 1 };
enum BusDirection { kInput = 0, kOutput = 1 };
enum BusType { kMain = 0, kAux = 1 };

struct BusInfo {
  int32_t mediaType;
  int32_t direction;
  int32_t channelCount;
  String128 name;
  int32_t busType;
  uint32_t flags; /* 1 = default active */
};

struct RoutingInfo {
  int32_t mediaType;
  int32_t busIndex;
  int32_t channel;
};

struct IComponent : IPluginBase {
  virtual tresult getControllerClassId(TUID classId) = 0;
  virtual tresult setIoMode(int32_t mode) = 0;
  virtual int32_t getBusCount(int32_t type, int32_t dir) = 0;
  virtual tresult getBusInfo(int32_t type, int32_t dir, int32_t index,
                             BusInfo &bus) = 0;
  virtual tresult getRoutingInfo(RoutingInfo &inInfo,
                                 RoutingInfo &outInfo) = 0;
  virtual tresult activateBus(int32_t type, int32_t dir, int32_t index,
                              TBool state) = 0;
  virtual tresult setActive(TBool state) = 0;
  virtual tresult setState(IBStream *state) = 0;
  virtual tresult getState(IBStream *state) = 0;
};

struct ProcessSetup {
  int32_t processMode; /* 0 realtime, 1 prefetch, 2 offline */
  int32_t symbolicSampleSize; /* 0 = 32-bit */
  int32_t maxSamplesPerBlock;
  double sampleRate;
};

struct AudioBusBuffers {
  int32_t numChannels;
  uint64_t silenceFlags;
  float **channelBuffers32;
};

struct IParameterChanges;
struct IEventList;
struct ProcessContext;

struct ProcessData {
  int32_t processMode;
  int32_t symbolicSampleSize;
  int32_t numSamples;
  int32_t numInputs;
  int32_t numOutputs;
  AudioBusBuffers *inputs;
  AudioBusBuffers *outputs;
  IParameterChanges *inputParameterChanges;
  IParameterChanges *outputParameterChanges;
  IEventList *inputEvents;
  IEventList *outputEvents;
  ProcessContext *processContext;
};

struct IAudioProcessor : FUnknown {
  virtual tresult setBusArrangements(SpeakerArrangement *inputs,
                                     int32_t numIns,
                                     SpeakerArrangement *outputs,
                                     int32_t numOuts) = 0;
  virtual tresult getBusArrangement(int32_t dir, int32_t index,
                                    SpeakerArrangement &arr) = 0;
  virtual tresult canProcessSampleSize(int32_t symbolicSampleSize) = 0;
  virtual uint32_t getLatencySamples() = 0;
  virtual tresult setupProcessing(ProcessSetup &setup) = 0;
  virtual tresult setProcessing(TBool state) = 0;
  virtual tresult process(ProcessData &data) = 0;
  virtual uint32_t getTailSamples() = 0;
};

struct ParameterInfo {
  ParamID id;
  String128 title;
  String128 shortTitle;
  String128 units;
  int32_t stepCount;
  ParamValue defaultNormalizedValue;
  UnitID unitId;
  int32_t flags;
};

enum ParameterFlags {
  kCanAutomate = 1 << 0,
  kIsReadOnly = 1 << 1,
  kIsWrapAround = 1 << 2,
  kIsList = 1 << 3,
  kIsHidden = 1 << 4,
  kIsProgramChange = 1 << 15,
  kIsBypass = 1 << 16
};

struct IComponentHandler : FUnknown {
  virtual tresult beginEdit(ParamID id) = 0;
  virtual tresult performEdit(ParamID id, ParamValue valueNormalized) = 0;
  virtual tresult endEdit(ParamID id) = 0;
  virtual tresult restartComponent(int32_t flags) = 0;
};

struct IPlugView;

struct IEditController : IPluginBase {
  virtual tresult setComponentState(IBStream *state) = 0;
  virtual tresult setState(IBStream *state) = 0;
  virtual tresult getState(IBStream *state) = 0;
  virtual int32_t getParameterCount() = 0;
  virtual tresult getParameterInfo(int32_t paramIndex,
                                   ParameterInfo &info) = 0;
  virtual tresult getParamStringByValue(ParamID id,
                                        ParamValue valueNormalized,
                                        String128 string) = 0;
  virtual tresult getParamValueByString(ParamID id, TChar *string,
                                        ParamValue &valueNormalized) = 0;
  virtual ParamValue normalizedParamToPlain(ParamID id,
                                            ParamValue valueNormalized) = 0;
  virtual ParamValue plainParamToNormalized(ParamID id,
                                            ParamValue plainValue) = 0;
  virtual ParamValue getParamNormalized(ParamID id) = 0;
  virtual tresult setParamNormalized(ParamID id, ParamValue value) = 0;
  virtual tresult setComponentHandler(IComponentHandler *handler) = 0;
  virtual IPlugView *createView(FIDString name) = 0;
};

struct IParamValueQueue : FUnknown {
  virtual ParamID getParameterId() = 0;
  virtual int32_t getPointCount() = 0;
  virtual tresult getPoint(int32_t index, int32_t &sampleOffset,
                           ParamValue &value) = 0;
  virtual tresult addPoint(int32_t sampleOffset, ParamValue value,
                           int32_t &index) = 0;
};

struct IParameterChanges : FUnknown {
  virtual int32_t getParameterCount() = 0;
  virtual IParamValueQueue *getParameterData(int32_t index) = 0;
  virtual IParamValueQueue *addParameterData(const ParamID &id,
                                             int32_t &index) = 0;
};

struct NoteOnEvent {
  int16_t channel;
  int16_t pitch;
  float tuning;
  float velocity;
  int32_t length;
  int32_t noteId;
};

struct NoteOffEvent {
  int16_t channel;
  int16_t pitch;
  float velocity;
  int32_t noteId;
  float tuning;
};

/* Note expression value event: typeId 2 is tuning, whose
 * normalized value maps 0..1 to -120..+120 semitones
 * (plain = 240 * (norm - 0.5)). It applies to the note
 * with the matching noteId, after its note-on. */
struct NoteExpressionValueEvent {
  uint32_t typeId;
  int32_t noteId;
  double value;
};

struct Event {
  int32_t busIndex;
  int32_t sampleOffset;
  double ppqPosition;
  uint16_t flags;
  uint16_t type; /* 0 note on, 1 note off, 4 note expression */
  union {
    NoteOnEvent noteOn;
    NoteOffEvent noteOff;
    NoteExpressionValueEvent noteExpressionValue;
    /* The full union also holds pointer-carrying members
     * (data, chord, note expression text), which give it
     * 8-byte alignment and put it at offset 24. A plain
     * char array here would silently shift noteOn. */
    void *reserved[5];
  };
};

static_assert(sizeof(NoteExpressionValueEvent) == 16,
              "note expression layout");
static_assert(offsetof(NoteExpressionValueEvent, value) == 8,
              "note expression value offset");
static_assert(offsetof(Event, noteOn) == 24, "event union offset");

struct IEventList : FUnknown {
  virtual int32_t getEventCount() = 0;
  virtual tresult getEvent(int32_t index, Event &e) = 0;
  virtual tresult addEvent(Event &e) = 0;
};

struct FrameRate {
  uint32_t framesPerSecond;
  uint32_t flags;
};

struct Chord {
  uint8_t keyNote;
  uint8_t rootNote;
  int16_t chordMask;
};

struct ProcessContext {
  uint32_t state;
  double sampleRate;
  int64_t projectTimeSamples;
  int64_t systemTime;
  int64_t continousTimeSamples;
  double projectTimeMusic;
  double barPositionMusic;
  double cycleStartMusic;
  double cycleEndMusic;
  double tempo;
  int32_t timeSigNumerator;
  int32_t timeSigDenominator;
  Chord chord;
  int32_t smpteOffsetSubframes;
  FrameRate frameRate;
  int32_t samplesToNextClock;
};

struct IAttributeList : FUnknown {
  virtual tresult setInt(const char *id, int64_t value) = 0;
  virtual tresult getInt(const char *id, int64_t &value) = 0;
  virtual tresult setFloat(const char *id, double value) = 0;
  virtual tresult getFloat(const char *id, double &value) = 0;
  virtual tresult setString(const char *id, const TChar *string) = 0;
  virtual tresult getString(const char *id, TChar *string,
                            uint32_t sizeInBytes) = 0;
  virtual tresult setBinary(const char *id, const void *data,
                            uint32_t sizeInBytes) = 0;
  virtual tresult getBinary(const char *id, const void *&data,
                            uint32_t &sizeInBytes) = 0;
};

struct IMessage : FUnknown {
  virtual FIDString getMessageID() = 0;
  virtual void setMessageID(FIDString id) = 0;
  virtual IAttributeList *getAttributes() = 0;
};

struct IConnectionPoint : FUnknown {
  virtual tresult connect(IConnectionPoint *other) = 0;
  virtual tresult disconnect(IConnectionPoint *other) = 0;
  virtual tresult notify(IMessage *message) = 0;
};

struct IHostApplication : FUnknown {
  virtual tresult getName(String128 name) = 0;
  virtual tresult createInstance(TUID cid, TUID iid, void **obj) = 0;
};

/* Linux run loop: a plug-in may query the host context for
 * IRunLoop during initialize, before any GUI exists, and
 * register file descriptors and timers it expects the host
 * to service. A headless host still owes this. */
struct IEventHandler : FUnknown {
  virtual void onFDIsSet(int fd) = 0;
};

struct ITimerHandler : FUnknown {
  virtual void onTimer() = 0;
};

struct IRunLoop : FUnknown {
  virtual tresult registerEventHandler(IEventHandler *handler, int fd) = 0;
  virtual tresult unregisterEventHandler(IEventHandler *handler) = 0;
  virtual tresult registerTimer(ITimerHandler *handler,
                                uint64_t milliseconds) = 0;
  virtual tresult unregisterTimer(ITimerHandler *handler) = 0;
};

} // namespace vst3

/* ---- host-side objects ---- */

namespace {

using namespace vst3;

std::string g_last_error = "no error";

void set_error(const std::string &message) { g_last_error = message; }

std::string utf16_to_utf8(const TChar *text, size_t max_chars) {
  std::string out;
  for (size_t i = 0; i < max_chars && text[i] != 0; i++) {
    uint32_t cp = text[i];
    if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < max_chars &&
        text[i + 1] >= 0xDC00 && text[i + 1] <= 0xDFFF) {
      cp = 0x10000 + ((cp - 0xD800) << 10) + (text[i + 1] - 0xDC00);
      i++;
    }
    if (cp < 0x80) {
      out += (char)cp;
    } else if (cp < 0x800) {
      out += (char)(0xC0 | (cp >> 6));
      out += (char)(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
      out += (char)(0xE0 | (cp >> 12));
      out += (char)(0x80 | ((cp >> 6) & 0x3F));
      out += (char)(0x80 | (cp & 0x3F));
    } else {
      out += (char)(0xF0 | (cp >> 18));
      out += (char)(0x80 | ((cp >> 12) & 0x3F));
      out += (char)(0x80 | ((cp >> 6) & 0x3F));
      out += (char)(0x80 | (cp & 0x3F));
    }
  }
  return out;
}

void utf8_to_utf16(const std::string &text, TChar *dest, size_t max_chars) {
  size_t n = text.size() < max_chars - 1 ? text.size() : max_chars - 1;
  for (size_t i = 0; i < n; i++) dest[i] = (TChar)(unsigned char)text[i];
  dest[n] = 0;
}

std::string clean_field(std::string text) {
  for (char &c : text) {
    if (c == '\t' || c == '\n' || c == '\r') c = ' ';
  }
  return text;
}

std::string tuid_hex(const TUID tuid) {
  static const char *digits = "0123456789ABCDEF";
  std::string out;
  for (int i = 0; i < 16; i++) {
    unsigned char b = (unsigned char)tuid[i];
    out += digits[b >> 4];
    out += digits[b & 15];
  }
  return out;
}

bool hex_tuid(const std::string &hex, TUID tuid) {
  if (hex.size() != 32) return false;
  for (int i = 0; i < 16; i++) {
    auto value = [](char c) -> int {
      if (c >= '0' && c <= '9') return c - '0';
      if (c >= 'a' && c <= 'f') return c - 'a' + 10;
      if (c >= 'A' && c <= 'F') return c - 'A' + 10;
      return -1;
    };
    int hi = value(hex[i * 2]);
    int lo = value(hex[i * 2 + 1]);
    if (hi < 0 || lo < 0) return false;
    tuid[i] = (char)((hi << 4) | lo);
  }
  return true;
}

/* Reference-counted base for host objects. Single thread,
 * like the rest of the experiment. */
template <typename Interface>
struct HostObject : Interface {
  int32_t refs = 1;
  uint32_t addRef() override { return (uint32_t)++refs; }
  uint32_t release() override {
    int32_t left = --refs;
    if (left == 0) delete this;
    return (uint32_t)(left < 0 ? 0 : left);
  }
  tresult queryInterface(const TUID iid, void **obj) override {
    if (!obj) return kInvalidArgument;
    *obj = nullptr;
    if (iid_equal(iid, iid_funknown()) || iid_equal(iid, own_iid())) {
      *obj = static_cast<Interface *>(this);
      addRef();
      return kResultOk;
    }
    return query_sibling(iid, obj);
  }
  virtual const Iid &own_iid() = 0;
  virtual tresult query_sibling(const TUID, void **) { return kNoInterface; }
  virtual ~HostObject() {}
};

struct MemoryStream : HostObject<IBStream> {
  std::vector<uint8_t> data;
  int64_t pos = 0;
  const Iid &own_iid() override { return iid_ibstream(); }
  tresult read(void *buffer, int32_t numBytes,
               int32_t *numBytesRead) override {
    int64_t available = (int64_t)data.size() - pos;
    if (available < 0) available = 0;
    int32_t count = numBytes < available ? numBytes : (int32_t)available;
    if (count > 0) memcpy(buffer, data.data() + pos, count);
    pos += count;
    if (numBytesRead) *numBytesRead = count;
    return kResultOk;
  }
  tresult write(void *buffer, int32_t numBytes,
                int32_t *numBytesWritten) override {
    if (pos + numBytes > (int64_t)data.size())
      data.resize((size_t)(pos + numBytes), 0);
    memcpy(data.data() + pos, buffer, numBytes);
    pos += numBytes;
    if (numBytesWritten) *numBytesWritten = numBytes;
    return kResultOk;
  }
  tresult seek(int64_t offset, int32_t mode, int64_t *result) override {
    int64_t next = mode == 0 ? offset
                   : mode == 1 ? pos + offset
                               : (int64_t)data.size() + offset;
    if (next < 0) next = 0;
    pos = next;
    if (result) *result = pos;
    return kResultOk;
  }
  tresult tell(int64_t *out) override {
    if (out) *out = pos;
    return kResultOk;
  }
};

struct AttributeList : HostObject<IAttributeList> {
  struct Value {
    int kind = 0; /* 0 int, 1 float, 2 string, 3 binary */
    int64_t i = 0;
    double f = 0;
    std::vector<TChar> s;
    std::vector<uint8_t> b;
  };
  std::map<std::string, Value> values;
  const Iid &own_iid() override { return iid_iattributelist(); }
  tresult setInt(const char *id, int64_t value) override {
    Value v; v.kind = 0; v.i = value; values[id] = v; return kResultOk;
  }
  tresult getInt(const char *id, int64_t &value) override {
    auto it = values.find(id);
    if (it == values.end() || it->second.kind != 0) return kResultFalse;
    value = it->second.i; return kResultOk;
  }
  tresult setFloat(const char *id, double value) override {
    Value v; v.kind = 1; v.f = value; values[id] = v; return kResultOk;
  }
  tresult getFloat(const char *id, double &value) override {
    auto it = values.find(id);
    if (it == values.end() || it->second.kind != 1) return kResultFalse;
    value = it->second.f; return kResultOk;
  }
  tresult setString(const char *id, const TChar *string) override {
    Value v; v.kind = 2;
    while (string && *string) v.s.push_back(*string++);
    v.s.push_back(0);
    values[id] = v; return kResultOk;
  }
  tresult getString(const char *id, TChar *string,
                    uint32_t sizeInBytes) override {
    auto it = values.find(id);
    if (it == values.end() || it->second.kind != 2) return kResultFalse;
    size_t chars = sizeInBytes / sizeof(TChar);
    size_t n = it->second.s.size() < chars ? it->second.s.size() : chars;
    memcpy(string, it->second.s.data(), n * sizeof(TChar));
    if (n == chars && chars > 0) string[chars - 1] = 0;
    return kResultOk;
  }
  tresult setBinary(const char *id, const void *data,
                    uint32_t sizeInBytes) override {
    Value v; v.kind = 3;
    const uint8_t *bytes = (const uint8_t *)data;
    v.b.assign(bytes, bytes + sizeInBytes);
    values[id] = v; return kResultOk;
  }
  tresult getBinary(const char *id, const void *&data,
                    uint32_t &sizeInBytes) override {
    auto it = values.find(id);
    if (it == values.end() || it->second.kind != 3) return kResultFalse;
    data = it->second.b.data();
    sizeInBytes = (uint32_t)it->second.b.size();
    return kResultOk;
  }
};

struct Message : HostObject<IMessage> {
  std::string id;
  AttributeList *attributes = new AttributeList();
  const Iid &own_iid() override { return iid_imessage(); }
  ~Message() override { attributes->release(); }
  FIDString getMessageID() override { return id.c_str(); }
  void setMessageID(FIDString message_id) override {
    id = message_id ? message_id : "";
  }
  IAttributeList *getAttributes() override {
    attributes->addRef();
    return attributes;
  }
};

struct ParamValueQueue : HostObject<IParamValueQueue> {
  ParamID id = 0;
  std::vector<std::pair<int32_t, ParamValue>> points;
  const Iid &own_iid() override { return iid_iparamvaluequeue(); }
  ParamID getParameterId() override { return id; }
  int32_t getPointCount() override { return (int32_t)points.size(); }
  tresult getPoint(int32_t index, int32_t &sampleOffset,
                   ParamValue &value) override {
    if (index < 0 || index >= (int32_t)points.size())
      return kInvalidArgument;
    sampleOffset = points[index].first;
    value = points[index].second;
    return kResultOk;
  }
  tresult addPoint(int32_t sampleOffset, ParamValue value,
                   int32_t &index) override {
    index = (int32_t)points.size();
    points.push_back({sampleOffset, value});
    return kResultOk;
  }
};

struct ParameterChanges : HostObject<IParameterChanges> {
  std::vector<ParamValueQueue *> queues;
  const Iid &own_iid() override { return iid_iparameterchanges(); }
  ~ParameterChanges() override {
    for (auto *queue : queues) queue->release();
  }
  int32_t getParameterCount() override { return (int32_t)queues.size(); }
  IParamValueQueue *getParameterData(int32_t index) override {
    if (index < 0 || index >= (int32_t)queues.size()) return nullptr;
    return queues[index];
  }
  IParamValueQueue *addParameterData(const ParamID &id,
                                     int32_t &index) override {
    for (size_t i = 0; i < queues.size(); i++) {
      if (queues[i]->id == id) {
        index = (int32_t)i;
        return queues[i];
      }
    }
    auto *queue = new ParamValueQueue();
    queue->id = id;
    index = (int32_t)queues.size();
    queues.push_back(queue);
    return queue;
  }
  void add(ParamID id, int32_t offset, ParamValue normalized) {
    int32_t index = 0;
    IParamValueQueue *queue = addParameterData(id, index);
    int32_t point_index = 0;
    queue->addPoint(offset, normalized, point_index);
  }
};

struct EventList : HostObject<IEventList> {
  std::vector<Event> events;
  const Iid &own_iid() override { return iid_ieventlist(); }
  int32_t getEventCount() override { return (int32_t)events.size(); }
  tresult getEvent(int32_t index, Event &e) override {
    if (index < 0 || index >= (int32_t)events.size())
      return kInvalidArgument;
    e = events[index];
    return kResultOk;
  }
  tresult addEvent(Event &e) override {
    events.push_back(e);
    return kResultOk;
  }
};

/* Shared host state: the three host faces (application,
 * run loop, component handler) are separate COM objects
 * over one state, so queryInterface can cross between
 * them the way a plug-in expects from a host context. */
struct HostState {
  struct FdHandler {
    IEventHandler *handler;
    int fd;
  };
  struct Timer {
    ITimerHandler *handler;
    uint64_t interval_ms;
    int64_t next_ms;
  };
  std::vector<FdHandler> fd_handlers;
  std::vector<Timer> timers;
  int32_t restart_flags = 0;
  int32_t perform_edit_count = 0;

  static int64_t now_ms() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
  }

  /* Service registered file descriptors and timers without
   * blocking. Offline rendering calls this between blocks;
   * a plug-in that registered a timer for its GUI gets
   * called, just not on a GUI thread. */
  void pump() {
    if (!fd_handlers.empty()) {
      std::vector<pollfd> fds;
      for (auto &entry : fd_handlers)
        fds.push_back({entry.fd, POLLIN, 0});
      if (poll(fds.data(), fds.size(), 0) > 0) {
        for (size_t i = 0; i < fds.size(); i++) {
          if (fds[i].revents & (POLLIN | POLLERR | POLLHUP))
            fd_handlers[i].handler->onFDIsSet(fd_handlers[i].fd);
        }
      }
    }
    int64_t now = now_ms();
    for (auto &timer : timers) {
      if (now >= timer.next_ms) {
        timer.next_ms = now + (int64_t)timer.interval_ms;
        timer.handler->onTimer();
      }
    }
  }
};

struct HostApplication;
struct RunLoop;
struct ComponentHandler;

struct HostFaces {
  HostState state;
  HostApplication *application = nullptr;
  RunLoop *run_loop = nullptr;
  ComponentHandler *handler = nullptr;
};

tresult query_face(HostFaces *faces, const TUID iid, void **obj);

struct HostApplication : HostObject<IHostApplication> {
  HostFaces *faces;
  explicit HostApplication(HostFaces *f) : faces(f) {}
  const Iid &own_iid() override { return iid_ihostapplication(); }
  tresult query_sibling(const TUID iid, void **obj) override {
    return query_face(faces, iid, obj);
  }
  tresult getName(String128 name) override {
    utf8_to_utf16("dawapp-playground", name, 128);
    return kResultOk;
  }
  tresult createInstance(TUID cid, TUID iid, void **obj) override {
    if (!obj) return kInvalidArgument;
    *obj = nullptr;
    if (iid_equal(cid, iid_imessage()) && iid_equal(iid, iid_imessage())) {
      *obj = static_cast<IMessage *>(new Message());
      return kResultOk;
    }
    if (iid_equal(cid, iid_iattributelist()) &&
        iid_equal(iid, iid_iattributelist())) {
      *obj = static_cast<IAttributeList *>(new AttributeList());
      return kResultOk;
    }
    return kNoInterface;
  }
};

struct RunLoop : HostObject<IRunLoop> {
  HostFaces *faces;
  explicit RunLoop(HostFaces *f) : faces(f) {}
  const Iid &own_iid() override { return iid_irunloop(); }
  tresult query_sibling(const TUID iid, void **obj) override {
    return query_face(faces, iid, obj);
  }
  tresult registerEventHandler(IEventHandler *handler, int fd) override {
    if (!handler) return kInvalidArgument;
    handler->addRef();
    faces->state.fd_handlers.push_back({handler, fd});
    return kResultOk;
  }
  tresult unregisterEventHandler(IEventHandler *handler) override {
    auto &handlers = faces->state.fd_handlers;
    for (size_t i = 0; i < handlers.size();) {
      if (handlers[i].handler == handler) {
        handlers[i].handler->release();
        handlers.erase(handlers.begin() + i);
      } else {
        i++;
      }
    }
    return kResultOk;
  }
  tresult registerTimer(ITimerHandler *handler,
                        uint64_t milliseconds) override {
    if (!handler) return kInvalidArgument;
    handler->addRef();
    faces->state.timers.push_back(
        {handler, milliseconds, HostState::now_ms() + (int64_t)milliseconds});
    return kResultOk;
  }
  tresult unregisterTimer(ITimerHandler *handler) override {
    auto &timers = faces->state.timers;
    for (size_t i = 0; i < timers.size();) {
      if (timers[i].handler == handler) {
        timers[i].handler->release();
        timers.erase(timers.begin() + i);
      } else {
        i++;
      }
    }
    return kResultOk;
  }
};

struct ComponentHandler : HostObject<IComponentHandler> {
  HostFaces *faces;
  explicit ComponentHandler(HostFaces *f) : faces(f) {}
  const Iid &own_iid() override { return iid_icomponenthandler(); }
  tresult query_sibling(const TUID iid, void **obj) override {
    return query_face(faces, iid, obj);
  }
  tresult beginEdit(ParamID) override { return kResultOk; }
  tresult performEdit(ParamID, ParamValue) override {
    faces->state.perform_edit_count++;
    return kResultOk;
  }
  tresult endEdit(ParamID) override { return kResultOk; }
  tresult restartComponent(int32_t flags) override {
    faces->state.restart_flags |= flags;
    return kResultOk;
  }
};

tresult query_face(HostFaces *faces, const TUID iid, void **obj) {
  if (!obj) return kInvalidArgument;
  *obj = nullptr;
  if (iid_equal(iid, iid_ihostapplication())) {
    *obj = static_cast<IHostApplication *>(faces->application);
  } else if (iid_equal(iid, iid_irunloop())) {
    *obj = static_cast<IRunLoop *>(faces->run_loop);
  } else if (iid_equal(iid, iid_icomponenthandler())) {
    *obj = static_cast<IComponentHandler *>(faces->handler);
  } else {
    return kNoInterface;
  }
  static_cast<FUnknown *>(*obj)->addRef();
  return kResultOk;
}

} // namespace

/* ---- instance ---- */

struct daw_vst3_buffer {
  std::vector<uint8_t> data;
};

struct daw_vst3_instance {
  void *library = nullptr;
  bool (*module_exit)() = nullptr;
  IPluginFactory *factory = nullptr;
  IComponent *component = nullptr;
  IAudioProcessor *processor = nullptr;
  IEditController *controller = nullptr;
  bool single_component = false;
  bool connected = false;
  HostFaces faces;

  std::string id;
  std::string name;
  std::string vendor;
  std::string version;
  std::string subcategories;
  int32_t audio_inputs = 0;
  int32_t audio_outputs = 0;
  int32_t input_channels = 0;
  int32_t output_channels = 0;
  int32_t note_inputs = 0;

  std::vector<ParameterInfo> parameters;
  /* Normalized values set outside process(), to inject at
   * the first block of the next render. VST3 has no flush
   * call: the processor only learns parameter values
   * through process(), so the host must carry them. */
  std::vector<std::pair<ParamID, ParamValue>> pending;
  /* Normalized values this host has set. The controller
   * is supposed to mirror parameter values, but a
   * single-component DPF plug-in's setParamNormalized is
   * a no-op (and an error for output parameters), so
   * reading values back from the controller returns stale
   * defaults while the processor has moved. The host
   * tracks what it set and reports that. */
  std::map<ParamID, ParamValue> tracked_values;

  bool setup_done = false;
  int32_t setup_rate = 0;
  int32_t setup_block = 0;
  int32_t setup_mode = 2; /* 0 realtime, 2 offline */
  bool streaming = false;
  int64_t project_time_samples = 0;
};

namespace {

std::string resolve_library_path(const std::string &path) {
  struct stat st;
  if (stat(path.c_str(), &st) != 0) return path;
  if (!S_ISDIR(st.st_mode)) return path;
  std::string trimmed = path;
  while (!trimmed.empty() && trimmed.back() == '/') trimmed.pop_back();
  size_t slash = trimmed.rfind('/');
  std::string base =
      slash == std::string::npos ? trimmed : trimmed.substr(slash + 1);
  if (base.size() > 5 && base.substr(base.size() - 5) == ".vst3")
    base = base.substr(0, base.size() - 5);
  return trimmed + "/Contents/x86_64-linux/" + base + ".so";
}

void refresh_parameters(daw_vst3_instance *instance) {
  instance->parameters.clear();
  if (!instance->controller) return;
  int32_t count = instance->controller->getParameterCount();
  for (int32_t i = 0; i < count; i++) {
    ParameterInfo info;
    memset(&info, 0, sizeof(info));
    if (instance->controller->getParameterInfo(i, info) == kResultOk)
      instance->parameters.push_back(info);
  }
}

const ParameterInfo *find_parameter(daw_vst3_instance *instance,
                                    ParamID id) {
  for (auto &info : instance->parameters) {
    if (info.id == id) return &info;
  }
  return nullptr;
}

ParamValue plain_of(daw_vst3_instance *instance, ParamID id,
                    ParamValue normalized) {
  if (!instance->controller) return normalized;
  return instance->controller->normalizedParamToPlain(id, normalized);
}

ParamValue normalized_of(daw_vst3_instance *instance, ParamID id,
                         ParamValue plain) {
  if (!instance->controller) return plain;
  ParamValue normalized =
      instance->controller->plainParamToNormalized(id, plain);
  if (normalized < 0.0) normalized = 0.0;
  if (normalized > 1.0) normalized = 1.0;
  return normalized;
}

void queue_all_parameters(daw_vst3_instance *instance) {
  if (!instance->controller) return;
  for (auto &info : instance->parameters) {
    /* Skip non-automatable parameters: DPF publishes
     * internal Buffer Size and Sample Rate parameters, and
     * feeding those back through process() reinitializes
     * the DSP instead of restoring it. */
    if (!(info.flags & kCanAutomate)) continue;
    instance->pending.push_back(
        {info.id, instance->controller->getParamNormalized(info.id)});
  }
}

bool setup_processing(daw_vst3_instance *instance, int32_t sample_rate,
                      int32_t block_frames, int32_t mode = 2) {
  if (instance->setup_done && instance->setup_rate == sample_rate &&
      instance->setup_block == block_frames && instance->setup_mode == mode)
    return true;
  if (!instance->processor) {
    set_error("plug-in has no audio processor");
    return false;
  }
  if (instance->setup_done) {
    instance->processor->setProcessing(0);
    instance->component->setActive(0);
  }
  /* Propose the arrangement each bus already reports:
   * stereo where the bus is stereo, mono where it is mono.
   * Forcing stereo on Nekobi's mono output makes DPF
   * iterate past its single output. */
  auto arrangement_for = [&](int32_t dir, int32_t index) {
    BusInfo bus;
    memset(&bus, 0, sizeof(bus));
    int32_t channels = 2;
    if (instance->component->getBusInfo(kAudio, dir, index, bus) ==
        kResultOk)
      channels = bus.channelCount;
    if (channels == 1) return (SpeakerArrangement)(1 << 19); /* mono */
    if (channels == 2) return (SpeakerArrangement)0x3;       /* L|R */
    return (SpeakerArrangement)0;
  };
  std::vector<SpeakerArrangement> in_arr;
  std::vector<SpeakerArrangement> out_arr;
  for (int32_t i = 0; i < instance->audio_inputs; i++)
    in_arr.push_back(arrangement_for(kInput, i));
  for (int32_t i = 0; i < instance->audio_outputs; i++)
    out_arr.push_back(arrangement_for(kOutput, i));
  instance->processor->setBusArrangements(
      in_arr.empty() ? nullptr : in_arr.data(), instance->audio_inputs,
      out_arr.empty() ? nullptr : out_arr.data(), instance->audio_outputs);
  ProcessSetup setup;
  setup.processMode = mode; /* 0 realtime, 2 offline */
  setup.symbolicSampleSize = 0;
  setup.maxSamplesPerBlock = block_frames;
  setup.sampleRate = sample_rate;
  if (instance->processor->setupProcessing(setup) != kResultOk) {
    set_error("setupProcessing failed");
    return false;
  }
  instance->component->setActive(1);
  instance->processor->setProcessing(1);
  instance->setup_done = true;
  instance->setup_rate = sample_rate;
  instance->setup_block = block_frames;
  instance->setup_mode = mode;
  return true;
}

void close_instance(daw_vst3_instance *instance) {
  if (!instance) return;
  if (instance->processor && instance->setup_done)
    instance->processor->setProcessing(0);
  if (instance->component && instance->setup_done)
    instance->component->setActive(0);
  if (instance->connected && instance->component && instance->controller) {
    auto *component_point =
        query<IConnectionPoint>(instance->component, iid_iconnectionpoint());
    auto *controller_point = query<IConnectionPoint>(
        instance->controller, iid_iconnectionpoint());
    if (component_point && controller_point) {
      component_point->disconnect(controller_point);
      controller_point->disconnect(component_point);
    }
    if (component_point) component_point->release();
    if (controller_point) controller_point->release();
  }
  if (instance->controller && !instance->single_component) {
    instance->controller->terminate();
    instance->controller->release();
  } else if (instance->controller) {
    instance->controller->release();
  }
  if (instance->processor) instance->processor->release();
  if (instance->component) {
    instance->component->terminate();
    instance->component->release();
  }
  if (instance->factory) instance->factory->release();
  if (instance->faces.application) instance->faces.application->release();
  if (instance->faces.run_loop) instance->faces.run_loop->release();
  if (instance->faces.handler) instance->faces.handler->release();
  for (auto &entry : instance->faces.state.fd_handlers)
    entry.handler->release();
  for (auto &timer : instance->faces.state.timers) timer.handler->release();
  if (instance->module_exit) instance->module_exit();
  if (instance->library) dlclose(instance->library);
  delete instance;
}

} // namespace

extern "C" {

int32_t daw_vst3_is_null(const void *ptr) { return ptr == nullptr ? 1 : 0; }

daw_vst3_buffer *daw_vst3_last_error(void) {
  auto *buffer = new daw_vst3_buffer();
  buffer->data.assign(g_last_error.begin(), g_last_error.end());
  return buffer;
}

daw_vst3_instance *daw_vst3_open(const uint8_t *path_bytes,
                                 const uint8_t *plugin_id_bytes) {
  std::string path = path_bytes ? (const char *)path_bytes : "";
  std::string wanted_id = plugin_id_bytes ? (const char *)plugin_id_bytes : "";
  auto *instance = new daw_vst3_instance();
  instance->faces.application = new HostApplication(&instance->faces);
  instance->faces.run_loop = new RunLoop(&instance->faces);
  instance->faces.handler = new ComponentHandler(&instance->faces);

  std::string library_path = resolve_library_path(path);
  instance->library = dlopen(library_path.c_str(), RTLD_NOW | RTLD_LOCAL);
  if (!instance->library) {
    set_error(std::string("dlopen failed: ") + dlerror());
    close_instance(instance);
    return nullptr;
  }
  auto module_entry = (bool (*)(void *))dlsym(instance->library, "ModuleEntry");
  instance->module_exit =
      (bool (*)())dlsym(instance->library, "ModuleExit");
  if (module_entry && !module_entry(instance->library)) {
    set_error("ModuleEntry failed");
    close_instance(instance);
    return nullptr;
  }
  auto get_factory =
      (IPluginFactory * (*)()) dlsym(instance->library, "GetPluginFactory");
  if (!get_factory) {
    set_error("GetPluginFactory not found");
    close_instance(instance);
    return nullptr;
  }
  instance->factory = get_factory();
  if (!instance->factory) {
    set_error("GetPluginFactory returned null");
    close_instance(instance);
    return nullptr;
  }
  auto *factory2 =
      query<IPluginFactory2>(instance->factory, iid_ipluginfactory2());
  auto *factory3 =
      query<IPluginFactory3>(instance->factory, iid_ipluginfactory3());
  if (factory3)
    factory3->setHostContext(
        static_cast<IHostApplication *>(instance->faces.application));

  /* Pick the first audio module class, or the class whose
   * id was named. A .vst3 file can also carry controller
   * classes and other categories; the abstraction's
   * descriptor id is the component class id. */
  TUID class_id;
  bool found = false;
  int32_t classes = instance->factory->countClasses();
  for (int32_t i = 0; i < classes && !found; i++) {
    PClassInfo2 info2;
    memset(&info2, 0, sizeof(info2));
    std::string category, name, vendor, version, subcategories;
    TUID cid;
    if (factory2 && factory2->getClassInfo2(i, &info2) == kResultOk) {
      memcpy(cid, info2.cid, 16);
      category = info2.category;
      name = info2.name;
      vendor = info2.vendor;
      version = info2.version;
      subcategories = info2.subCategories;
    } else {
      PClassInfo info;
      memset(&info, 0, sizeof(info));
      if (instance->factory->getClassInfo(i, &info) != kResultOk) continue;
      memcpy(cid, info.cid, 16);
      category = info.category;
      name = info.name;
    }
    if (category != "Audio Module Class") continue;
    if (!wanted_id.empty() && tuid_hex(cid) != wanted_id) {
      TUID wanted;
      if (!hex_tuid(wanted_id, wanted) || memcmp(wanted, cid, 16) != 0)
        continue;
    }
    memcpy(class_id, cid, 16);
    instance->id = tuid_hex(cid);
    instance->name = name;
    instance->vendor = vendor;
    instance->version = version;
    instance->subcategories = subcategories;
    found = true;
  }
  if (factory2) factory2->release();
  if (factory3) factory3->release();
  if (!found) {
    set_error("no audio module class found in " + path);
    close_instance(instance);
    return nullptr;
  }
  if (instance->vendor.empty()) {
    PFactoryInfo factory_info;
    memset(&factory_info, 0, sizeof(factory_info));
    if (instance->factory->getFactoryInfo(&factory_info) == kResultOk)
      instance->vendor = factory_info.vendor;
  }

  void *component_obj = nullptr;
  if (instance->factory->createInstance(
          class_id, (FIDString)iid_icomponent().bytes, &component_obj) !=
          kResultOk ||
      !component_obj) {
    set_error("createInstance for IComponent failed");
    close_instance(instance);
    return nullptr;
  }
  instance->component = static_cast<IComponent *>(component_obj);
  if (instance->component->initialize(static_cast<IHostApplication *>(
          instance->faces.application)) != kResultOk) {
    set_error("component initialize failed");
    close_instance(instance);
    return nullptr;
  }
  instance->processor =
      query<IAudioProcessor>(instance->component, iid_iaudioprocessor());

  /* The controller: a separate class, or the same object
   * in single-component plug-ins. */
  TUID controller_id;
  memset(controller_id, 0, 16);
  tresult controller_result =
      instance->component->getControllerClassId(controller_id);
  bool separate = controller_result == kResultOk &&
                  memcmp(controller_id, class_id, 16) != 0;
  if (separate) {
    void *controller_obj = nullptr;
    if (instance->factory->createInstance(
            controller_id, (FIDString)iid_ieditcontroller().bytes,
            &controller_obj) == kResultOk &&
        controller_obj) {
      instance->controller = static_cast<IEditController *>(controller_obj);
      instance->controller->initialize(static_cast<IHostApplication *>(
          instance->faces.application));
    }
  }
  if (!instance->controller) {
    instance->controller =
        query<IEditController>(instance->component, iid_ieditcontroller());
    instance->single_component = instance->controller != nullptr;
  }
  if (instance->controller) {
    instance->controller->setComponentHandler(
        static_cast<IComponentHandler *>(instance->faces.handler));
    if (!instance->single_component) {
      auto *component_point = query<IConnectionPoint>(
          instance->component, iid_iconnectionpoint());
      auto *controller_point = query<IConnectionPoint>(
          instance->controller, iid_iconnectionpoint());
      if (component_point && controller_point) {
        component_point->connect(controller_point);
        controller_point->connect(component_point);
        instance->connected = true;
      }
      if (component_point) component_point->release();
      if (controller_point) controller_point->release();
    }
    /* Give the controller the component's initial state. */
    auto *stream = new MemoryStream();
    if (instance->component->getState(stream) == kResultOk) {
      stream->pos = 0;
      instance->controller->setComponentState(stream);
    }
    stream->release();
  }

  instance->audio_inputs =
      instance->component->getBusCount(kAudio, kInput);
  instance->audio_outputs =
      instance->component->getBusCount(kAudio, kOutput);
  instance->note_inputs = instance->component->getBusCount(kEvent, kInput);
  auto bus_channels = [&](int32_t dir) {
    if (instance->component->getBusCount(kAudio, dir) < 1) return 0;
    BusInfo bus;
    memset(&bus, 0, sizeof(bus));
    if (instance->component->getBusInfo(kAudio, dir, 0, bus) != kResultOk)
      return 0;
    return bus.channelCount;
  };
  instance->input_channels = bus_channels(kInput);
  instance->output_channels = bus_channels(kOutput);
  for (int32_t type = 0; type <= 1; type++) {
    for (int32_t dir = 0; dir <= 1; dir++) {
      int32_t count = instance->component->getBusCount(type, dir);
      for (int32_t i = 0; i < count; i++) {
        BusInfo bus;
        memset(&bus, 0, sizeof(bus));
        bool activate = i == 0;
        if (instance->component->getBusInfo(type, dir, i, bus) == kResultOk)
          activate = activate || (bus.flags & 1) != 0;
        if (activate) instance->component->activateBus(type, dir, i, 1);
      }
    }
  }
  refresh_parameters(instance);
  instance->faces.state.pump();
  return instance;
}

void daw_vst3_close(daw_vst3_instance *instance) {
  close_instance(instance);
}

daw_vst3_buffer *daw_vst3_descriptor(daw_vst3_instance *instance) {
  auto *buffer = new daw_vst3_buffer();
  std::string features = instance->subcategories;
  for (char &c : features) {
    if (c == '|') c = ',';
  }
  uint32_t latency =
      instance->processor ? instance->processor->getLatencySamples() : 0;
  uint32_t tail =
      instance->processor ? instance->processor->getTailSamples() : 0;
  char line[1024];
  std::string text;
  auto add = [&](const char *key, const std::string &value) {
    text += key;
    text += "\t";
    text += clean_field(value);
    text += "\n";
  };
  add("format", "vst3");
  add("id", instance->id);
  add("name", instance->name);
  add("vendor", instance->vendor);
  add("version", instance->version);
  add("description", "");
  add("features", features);
  snprintf(line, sizeof(line), "%d", instance->audio_inputs);
  add("audio_inputs", line);
  snprintf(line, sizeof(line), "%d", instance->audio_outputs);
  add("audio_outputs", line);
  snprintf(line, sizeof(line), "%d", instance->input_channels);
  add("input_channels", line);
  snprintf(line, sizeof(line), "%d", instance->output_channels);
  add("output_channels", line);
  snprintf(line, sizeof(line), "%d", instance->note_inputs);
  add("note_inputs", line);
  add("has_state", "1");
  snprintf(line, sizeof(line), "%u", latency);
  add("latency_samples", line);
  snprintf(line, sizeof(line), "%u", tail);
  add("tail_samples", line);
  add("single_component", instance->single_component ? "1" : "0");
  buffer->data.assign(text.begin(), text.end());
  return buffer;
}

int32_t daw_vst3_param_count(daw_vst3_instance *instance) {
  return (int32_t)instance->parameters.size();
}

daw_vst3_buffer *daw_vst3_param_info(daw_vst3_instance *instance,
                                     int32_t index) {
  if (index < 0 || index >= (int32_t)instance->parameters.size())
    return nullptr;
  const ParameterInfo &info = instance->parameters[index];
  std::string name = utf16_to_utf8(info.title, 128);
  if (name.empty()) name = utf16_to_utf8(info.shortTitle, 128);
  double min_value = plain_of(instance, info.id, 0.0);
  double max_value = plain_of(instance, info.id, 1.0);
  if (min_value > max_value) {
    double swap = min_value;
    min_value = max_value;
    max_value = swap;
  }
  double default_value = plain_of(instance, info.id,
                                  info.defaultNormalizedValue);
  auto tracked = instance->tracked_values.find(info.id);
  double value = plain_of(
      instance, info.id,
      tracked != instance->tracked_values.end()
          ? tracked->second
          : instance->controller->getParamNormalized(info.id));
  uint32_t flags = 0;
  if (info.stepCount > 0) flags |= 1;      /* CLAP stepped */
  if (info.flags & kCanAutomate) flags |= 32; /* CLAP automatable */
  char numbers[256];
  snprintf(numbers, sizeof(numbers), "%.17g\t%.17g\t%.17g\t%u\t%.17g",
           min_value, max_value, default_value, flags, value);
  std::string text = std::to_string(info.id) + "\t" + clean_field(name) +
                     "\t\t" + numbers;
  auto *buffer = new daw_vst3_buffer();
  buffer->data.assign(text.begin(), text.end());
  return buffer;
}

double daw_vst3_param_value(daw_vst3_instance *instance, uint32_t param_id) {
  auto tracked = instance->tracked_values.find(param_id);
  if (tracked != instance->tracked_values.end())
    return plain_of(instance, param_id, tracked->second);
  if (!instance->controller) return 0.0;
  return plain_of(instance, param_id,
                  instance->controller->getParamNormalized(param_id));
}

int32_t daw_vst3_param_set(daw_vst3_instance *instance, uint32_t param_id,
                           double value) {
  if (!instance->controller || !find_parameter(instance, param_id)) {
    set_error("unknown parameter id");
    return 0;
  }
  ParamValue normalized = normalized_of(instance, param_id, value);
  /* Tell the controller, but do not fail if it refuses:
   * the processor is authoritative for the sound and
   * receives the value through the pending queue. Kars
   * (single component) rejects Sustain here and still
   * applies it in process(). */
  instance->controller->setParamNormalized(param_id, normalized);
  instance->tracked_values[param_id] = normalized;
  instance->pending.push_back({param_id, normalized});
  instance->faces.state.pump();
  return 1;
}

/* State container: magic, component stream, controller
 * stream. VST3's two streams do not fit the abstraction's
 * one blob without a container of our own; a blob without
 * the magic is read as a raw component state, which is
 * what another DAW would hand over. */
daw_vst3_buffer *daw_vst3_render(daw_vst3_instance *instance,
                                 const uint8_t *events, int32_t events_length,
                                 const uint8_t *input, int32_t input_length,
                                 int32_t frames, int32_t sample_rate,
                                 int32_t block_frames);

const char *kStateMagic = "DAWVST3STATE1\n";

void append_u64(std::vector<uint8_t> &out, uint64_t value) {
  for (int i = 0; i < 8; i++) out.push_back((uint8_t)(value >> (i * 8)));
}

bool read_u64(const uint8_t *data, int32_t length, int32_t &pos,
              uint64_t &value) {
  if (pos + 8 > length) return false;
  value = 0;
  for (int i = 0; i < 8; i++) value |= (uint64_t)data[pos + i] << (i * 8);
  pos += 8;
  return true;
}

daw_vst3_buffer *daw_vst3_state_save(daw_vst3_instance *instance) {
  /* Flush parameters set outside process() before asking
   * for state, or the component stream captures stale
   * values while the controller stream has the new ones,
   * and the two disagree on load. The specification's
   * flush is a zero-sample process call; DPF ignores
   * parameter changes in zero-sample calls, so render one
   * silent block instead. That advances a reverb tail by
   * one block, which is the price of a consistent state. */
  if (!instance->pending.empty()) {
    int32_t rate = instance->setup_done ? instance->setup_rate : 44100;
    int32_t block = instance->setup_done ? instance->setup_block : 512;
    daw_vst3_buffer *flushed =
        daw_vst3_render(instance, nullptr, 0, nullptr, 0, block, rate, block);
    if (flushed) daw_vst3_buffer_free(flushed);
  }
  auto *component_stream = new MemoryStream();
  if (instance->component->getState(component_stream) != kResultOk) {
    component_stream->release();
    set_error("component getState failed");
    return nullptr;
  }
  std::vector<uint8_t> controller_state;
  if (instance->controller) {
    auto *controller_stream = new MemoryStream();
    if (instance->controller->getState(controller_stream) == kResultOk)
      controller_state = controller_stream->data;
    controller_stream->release();
  }
  auto *buffer = new daw_vst3_buffer();
  buffer->data.assign(kStateMagic, kStateMagic + strlen(kStateMagic));
  append_u64(buffer->data, component_stream->data.size());
  buffer->data.insert(buffer->data.end(), component_stream->data.begin(),
                      component_stream->data.end());
  append_u64(buffer->data, controller_state.size());
  buffer->data.insert(buffer->data.end(), controller_state.begin(),
                      controller_state.end());
  component_stream->release();
  return buffer;
}

int32_t daw_vst3_state_load(daw_vst3_instance *instance,
                            const uint8_t *data, int32_t length) {
  std::vector<uint8_t> component_state;
  std::vector<uint8_t> controller_state;
  size_t magic_length = strlen(kStateMagic);
  if (length >= (int32_t)magic_length &&
      memcmp(data, kStateMagic, magic_length) == 0) {
    int32_t pos = (int32_t)magic_length;
    uint64_t component_length = 0;
    uint64_t controller_length = 0;
    if (!read_u64(data, length, pos, component_length) ||
        pos + (int64_t)component_length > length) {
      set_error("truncated state container");
      return 0;
    }
    component_state.assign(data + pos, data + pos + component_length);
    pos += (int32_t)component_length;
    if (!read_u64(data, length, pos, controller_length) ||
        pos + (int64_t)controller_length > length) {
      set_error("truncated state container");
      return 0;
    }
    controller_state.assign(data + pos, data + pos + controller_length);
  } else {
    component_state.assign(data, data + length);
  }
  auto *stream = new MemoryStream();
  stream->data = component_state;
  tresult result = instance->component->setState(stream);
  stream->release();
  if (result != kResultOk) {
    set_error("component setState failed");
    return 0;
  }
  if (instance->controller) {
    auto *component_stream = new MemoryStream();
    component_stream->data = component_state;
    instance->controller->setComponentState(component_stream);
    component_stream->release();
    if (!controller_state.empty()) {
      auto *controller_stream = new MemoryStream();
      controller_stream->data = controller_state;
      instance->controller->setState(controller_stream);
      controller_stream->release();
    }
  }
  refresh_parameters(instance);
  instance->tracked_values.clear();
  if (instance->controller) {
    for (auto &info : instance->parameters) {
      if (info.flags & kCanAutomate)
        instance->tracked_values[info.id] =
            instance->controller->getParamNormalized(info.id);
    }
  }
  queue_all_parameters(instance);
  instance->faces.state.pump();
  return 1;
}

struct DecodedEvent {
  int32_t sample;
  uint32_t kind;
  int32_t key;
  uint32_t param_id;
  float value;
  float cents;
};

daw_vst3_buffer *render_internal(daw_vst3_instance *instance,
                                 const uint8_t *events_bytes,
                                 int32_t events_length, const uint8_t *input,
                                 int32_t input_length, int32_t frames,
                                 int32_t sample_rate, int32_t block_frames,
                                 int32_t mode) {
  if (block_frames <= 0) block_frames = 512;
  if (!setup_processing(instance, sample_rate, block_frames, mode))
    return nullptr;
  std::vector<DecodedEvent> events;
  for (int32_t offset = 0; offset + DAW_VST3_EVENT_BYTES <= events_length;
       offset += DAW_VST3_EVENT_BYTES) {
    const uint8_t *record = events_bytes + offset;
    auto u32 = [&](int at) {
      return (uint32_t)record[at] | ((uint32_t)record[at + 1] << 8) |
             ((uint32_t)record[at + 2] << 16) |
             ((uint32_t)record[at + 3] << 24);
    };
    DecodedEvent event;
    event.sample = (int32_t)u32(0);
    event.kind = u32(4);
    event.key = (int32_t)u32(8);
    event.param_id = u32(12);
    uint32_t bits = u32(16);
    memcpy(&event.value, &bits, 4);
    bits = u32(20);
    memcpy(&event.cents, &bits, 4);
    events.push_back(event);
  }
  const float *input_samples = (const float *)input;
  int32_t input_frames = input_length / 8;
  auto *buffer = new daw_vst3_buffer();
  buffer->data.resize((size_t)frames * 8, 0);
  float *output_samples = (float *)buffer->data.data();

  int32_t in_buses = instance->audio_inputs > 0 ? instance->audio_inputs : 0;
  int32_t out_buses = instance->audio_outputs > 0 ? instance->audio_outputs : 0;
  std::vector<std::vector<float>> in_storage;
  std::vector<std::vector<float>> out_storage;
  std::vector<AudioBusBuffers> in_buffers(in_buses);
  std::vector<AudioBusBuffers> out_buffers(out_buses);
  std::vector<std::vector<float *>> in_pointers(in_buses);
  std::vector<std::vector<float *>> out_pointers(out_buses);
  auto bus_channel_count = [&](int32_t dir, int32_t index) {
    /* After setBusArrangements the arrangement, not the
     * bus info, says how many channel buffers process()
     * will touch. Nekobi reports a mono bus but accepts a
     * stereo arrangement; sizing buffers from the bus info
     * alone crashes it. */
    if (instance->processor) {
      SpeakerArrangement arrangement = 0;
      if (instance->processor->getBusArrangement(dir, index, arrangement) ==
              kResultOk &&
          arrangement != 0) {
        int32_t channels = 0;
        while (arrangement) {
          channels += (int32_t)(arrangement & 1);
          arrangement >>= 1;
        }
        return channels;
      }
    }
    BusInfo bus;
    memset(&bus, 0, sizeof(bus));
    if (instance->component->getBusInfo(kAudio, dir, index, bus) ==
        kResultOk)
      return bus.channelCount > 0 ? bus.channelCount : 2;
    return 2;
  };
  for (int32_t i = 0; i < in_buses; i++) {
    int32_t channels = bus_channel_count(kInput, i);
    in_storage.push_back(std::vector<float>((size_t)channels * block_frames));
    in_pointers[i].resize(channels);
    in_buffers[i].numChannels = channels;
    in_buffers[i].silenceFlags = 0;
    in_buffers[i].channelBuffers32 = in_pointers[i].data();
  }
  for (int32_t i = 0; i < out_buses; i++) {
    int32_t channels = bus_channel_count(kOutput, i);
    out_storage.push_back(std::vector<float>((size_t)channels * block_frames));
    out_pointers[i].resize(channels);
    out_buffers[i].numChannels = channels;
    out_buffers[i].silenceFlags = 0;
    out_buffers[i].channelBuffers32 = out_pointers[i].data();
  }

  size_t event_index = 0;
  int32_t next_note_id = 1;
  for (int32_t start = 0; start < frames; start += block_frames) {
    int32_t count = frames - start < block_frames ? frames - start
                                                  : block_frames;
    for (int32_t i = 0; i < in_buses; i++) {
      int32_t channels = in_buffers[i].numChannels;
      for (int32_t c = 0; c < channels; c++) {
        float *dest = in_storage[i].data() + (size_t)c * block_frames;
        in_pointers[i][c] = dest;
        for (int32_t s = 0; s < count; s++) {
          int32_t frame = start + s;
          dest[s] = (i == 0 && frame < input_frames)
                        ? input_samples[frame * 2 + (c < 2 ? c : 1)]
                        : 0.0f;
        }
      }
      in_buffers[i].silenceFlags = 0;
    }
    for (int32_t i = 0; i < out_buses; i++) {
      int32_t channels = out_buffers[i].numChannels;
      for (int32_t c = 0; c < channels; c++) {
        float *dest = out_storage[i].data() + (size_t)c * block_frames;
        out_pointers[i][c] = dest;
        memset(dest, 0, sizeof(float) * count);
      }
      out_buffers[i].silenceFlags = 0;
    }

    auto *input_events = new EventList();
    auto *output_events = new EventList();
    auto *input_changes = new ParameterChanges();
    auto *output_changes = new ParameterChanges();
    if (start == 0) {
      for (auto &pending : instance->pending)
        input_changes->add(pending.first, 0, pending.second);
      instance->pending.clear();
    }
    while (event_index < events.size() &&
           events[event_index].sample < start + count) {
      const DecodedEvent &decoded = events[event_index++];
      int32_t offset = decoded.sample - start;
      if (offset < 0) offset = 0;
      if (decoded.kind == DAW_VST3_EVENT_PARAM) {
        input_changes->add(decoded.param_id, offset,
                           normalized_of(instance, decoded.param_id,
                                         decoded.value));
        instance->tracked_values[decoded.param_id] =
            normalized_of(instance, decoded.param_id, decoded.value);
        if (instance->controller)
          instance->controller->setParamNormalized(
              decoded.param_id,
              normalized_of(instance, decoded.param_id, decoded.value));
      } else {
        Event event;
        memset(&event, 0, sizeof(event));
        event.busIndex = 0;
        event.sampleOffset = offset;
        event.ppqPosition = 0;
        event.flags = 1; /* live */
        int32_t note_id = -1;
        if (decoded.kind == DAW_VST3_EVENT_NOTE_ON) {
          /* The cents travel twice: in the note-on tuning
           * field (1.0 is one cent) and, for a note with a
           * deviation, in a tuning note expression right
           * after the note-on. Plug-ins differ in which of
           * the two they read; plugin_cli's tuning check
           * measures the result. The note id is what ties
           * the expression to this note. */
          note_id = next_note_id++;
          event.type = 0;
          event.noteOn.channel = 0;
          event.noteOn.pitch = (int16_t)decoded.key;
          event.noteOn.tuning = decoded.cents;
          event.noteOn.velocity = decoded.value;
          event.noteOn.length = 0;
          event.noteOn.noteId = note_id;
        } else {
          event.type = 1;
          event.noteOff.channel = 0;
          event.noteOff.pitch = (int16_t)decoded.key;
          event.noteOff.velocity = 0;
          event.noteOff.noteId = -1;
          event.noteOff.tuning = decoded.cents;
        }
        input_events->events.push_back(event);
        if (note_id >= 0 && decoded.cents != 0.0f) {
          Event expression;
          memset(&expression, 0, sizeof(expression));
          expression.busIndex = 0;
          expression.sampleOffset = offset;
          expression.ppqPosition = 0;
          expression.flags = 1; /* live */
          expression.type = 4;  /* note expression value */
          expression.noteExpressionValue.typeId = 2; /* tuning */
          expression.noteExpressionValue.noteId = note_id;
          expression.noteExpressionValue.value =
              0.5 + (decoded.cents / 100.0) / 240.0;
          input_events->events.push_back(expression);
        }
      }
    }

    ProcessContext context;
    memset(&context, 0, sizeof(context));
    context.state = (1 << 1) | (1 << 9) | (1 << 10) | (1 << 13);
    context.sampleRate = sample_rate;
    context.projectTimeSamples = instance->project_time_samples;
    context.continousTimeSamples = instance->project_time_samples;
    context.projectTimeMusic =
        instance->project_time_samples * 2.0 / sample_rate;
    context.tempo = 120.0;
    context.timeSigNumerator = 4;
    context.timeSigDenominator = 4;

    ProcessData data;
    memset(&data, 0, sizeof(data));
    data.processMode = instance->setup_mode;
    data.symbolicSampleSize = 0;
    data.numSamples = count;
    data.numInputs = in_buses;
    data.numOutputs = out_buses;
    data.inputs = in_buses ? in_buffers.data() : nullptr;
    data.outputs = out_buses ? out_buffers.data() : nullptr;
    data.inputParameterChanges = input_changes;
    data.outputParameterChanges = output_changes;
    data.inputEvents = input_events;
    data.outputEvents = output_events;
    data.processContext = &context;
    tresult result = instance->processor->process(data);
    input_events->release();
    output_events->release();
    input_changes->release();
    output_changes->release();
    if (result != kResultOk) {
      set_error("process failed");
      delete buffer;
      return nullptr;
    }
    instance->project_time_samples += count;
    if (out_buses > 0) {
      int32_t channels = out_buffers[0].numChannels;
      for (int32_t s = 0; s < count; s++) {
        float left = out_storage[0][s];
        float right = channels > 1
                          ? out_storage[0][(size_t)block_frames + s]
                          : left;
        output_samples[(start + s) * 2] = left;
        output_samples[(start + s) * 2 + 1] = right;
      }
    }
    instance->faces.state.pump();
  }
  return buffer;
}

daw_vst3_buffer *daw_vst3_render(daw_vst3_instance *instance,
                                 const uint8_t *events, int32_t events_length,
                                 const uint8_t *input, int32_t input_length,
                                 int32_t frames, int32_t sample_rate,
                                 int32_t block_frames) {
  return render_internal(instance, events, events_length, input, input_length,
                         frames, sample_rate, block_frames, 2);
}

/* Streaming: the same processing setup with the realtime
 * process mode, kept active across blocks. Unlike the CLAP
 * host there is no separate buffer allocation to do: the
 * setup already persists between render calls, which is
 * why the offline render never lost state between blocks.
 * Per-block allocation inside render_internal remains, and
 * is measured as part of the block time. */
int32_t daw_vst3_stream_start(daw_vst3_instance *instance,
                              int32_t sample_rate, int32_t block_frames) {
  if (instance->streaming) {
    set_error("stream already started");
    return 0;
  }
  if (!setup_processing(instance, sample_rate, block_frames, 0)) return 0;
  instance->streaming = true;
  instance->project_time_samples = 0;
  return 1;
}

daw_vst3_buffer *daw_vst3_stream_process(daw_vst3_instance *instance,
                                         const uint8_t *events,
                                         int32_t events_length,
                                         const uint8_t *input,
                                         int32_t input_length,
                                         int32_t frames) {
  if (!instance->streaming) {
    set_error("stream not started");
    return nullptr;
  }
  if (frames <= 0 || frames > instance->setup_block) {
    set_error("frames must be within the stream block size");
    return nullptr;
  }
  return render_internal(instance, events, events_length, input, input_length,
                         frames, instance->setup_rate, instance->setup_block,
                         0);
}

void daw_vst3_stream_stop(daw_vst3_instance *instance) {
  if (!instance->streaming) return;
  instance->streaming = false;
  if (instance->processor && instance->setup_done)
    instance->processor->setProcessing(0);
  if (instance->component && instance->setup_done)
    instance->component->setActive(0);
  instance->setup_done = false;
  instance->faces.state.pump();
}

int32_t daw_vst3_buffer_length(const daw_vst3_buffer *buffer) {
  return buffer ? (int32_t)buffer->data.size() : 0;
}

const uint8_t *daw_vst3_buffer_data(const daw_vst3_buffer *buffer) {
  return buffer ? buffer->data.data() : nullptr;
}

void daw_vst3_buffer_copy(const daw_vst3_buffer *buffer, uint8_t *dest,
                          int32_t length) {
  if (!buffer || !dest) return;
  int32_t count = length < (int32_t)buffer->data.size()
                      ? length
                      : (int32_t)buffer->data.size();
  memcpy(dest, buffer->data.data(), count);
}

void daw_vst3_buffer_free(daw_vst3_buffer *buffer) { delete buffer; }

} // extern "C"
