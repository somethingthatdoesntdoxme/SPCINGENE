// Space Invaders Infinity Gene (XBLA, 58410A4D) - invisible saving.
//
// On a real 360 the boot flow walks the player through Xbox LIVE / storage device /
// "create save data?" prompts. Here there's one local profile and one storage device, so
// those questions only ever have one sensible answer. This hook answers them the way a
// player would and skips the auto-save notices, so the game silently selects the HDD,
// creates its save on first run and loads it on later runs. The save itself is a normal
// 360 content package on disk:
//   <user_data_root>\B13EBABEBABEBABE\58410A4D\00000001\SPACE_INVADERS_INFINITY_GENE_SAVEDATA\
//
// Prompts that need a real decision (e.g. "save data may be corrupted, discard it?") are
// still shown. Run with --siig_show_boot_prompts=true to get the original behaviour back.

#include "generated/default/siig_init.h"

#include <rex/cvar.h>
#include <rex/hook.h>
#include <rex/logging.h>

REXCVAR_DEFINE_BOOL(siig_show_boot_prompts, false, "SIIG",
                    "Show the game's Xbox LIVE / storage device / save data prompts instead of "
                    "answering them automatically");

namespace {

// Global the boot state machine (sub_82198B38) reads once a prompt closes:
// 1 = first option, 2 = second option, -1 = still waiting.
constexpr uint32_t kPromptAnswer = 0x825443D4;
// Set when the prompt box has finished closing (cleared when one opens).
constexpr uint32_t kPromptClosed = 0x82569E40;
// The prompt dialog object lives at this+24; byte +124 = "player has answered".
constexpr uint32_t kDialogPtrOffset = 24;
constexpr uint32_t kDialogAnsweredOffset = 124;

// Prompt types for sub_82198618 (index into its jump table -> message key).
enum : uint32_t {
  kPromptNoProfile = 0,       // SAVE_TEXTS10        "No gamer profile has been selected..."
  kPromptNotOnLive = 1,       // SAVE_TEXTS11        "You are not connected to Xbox LIVE..."
  kPromptNoStorage = 2,       // SAVE_TEXTS12        "No storage device has been selected..."
  kPromptStorageSet = 3,      // SAVE_TEXTA10_XBOX   "The storage device has been selected..."
  kPromptAutoSave = 4,        // SAVE_TEXTA11_XBOX   "This game uses an auto-save feature..."
  kPromptNoSaveData = 5,      // SAVE_TEXTS14        "There is no save data... Create new data?"
};

// Which option to pick automatically (0 = leave the prompt to the player).
uint32_t AutoAnswer(uint32_t prompt) {
  switch (prompt) {
    case kPromptNotOnLive: return 2;   // "Continue without connecting"
    case kPromptNoStorage: return 1;   // "Select storage device" (runtime picks the HDD silently)
    case kPromptStorageSet:            // OK-only notices
    case kPromptAutoSave: return 1;
    case kPromptNoSaveData: return 1;  // "Yes" - create new save data
    default: return 0;
  }
}

}  // namespace

// sub_82198618(this, prompt_type): fills in and opens one of the boot flow's prompt boxes.
// We let it open as normal, then answer it at once exactly as a button press would: set the
// answer, mark the dialog answered and closed. sub_8218A318 (the state machine's "is the
// prompt still up?" check) then reports it finished on the next frame.
REX_HOOK_RAW(sub_82198618) {
  const uint32_t self = ctx.r3.u32;
  const uint32_t prompt = ctx.r4.u32;
  __imp__sub_82198618(ctx, base);
  if (REXCVAR_GET(siig_show_boot_prompts)) return;
  const uint32_t answer = AutoAnswer(prompt);
  if (!answer) return;
  const uint32_t dialog = REX_LOAD_U32(self + kDialogPtrOffset);
  REX_STORE_U32(kPromptAnswer, answer);
  REX_STORE_U8(dialog + kDialogAnsweredOffset, 1);
  REX_STORE_U8(kPromptClosed, 1);
  // Release the prompt's text objects so the box never draws for its last frames.
  const uint32_t saved_r3 = ctx.r3.u32;
  for (uint32_t slot : {128u, 136u, 140u, 144u}) {
    ctx.r3.u64 = dialog + slot;
    ctx.r4.u64 = 0;
    sub_8219B420(ctx, base);
  }
  ctx.r3.u64 = saved_r3;
  REX_STORE_U32(dialog + 8, 0);  // dialog type 0 = no options (what its reset sets)
  REXKRNL_INFO("SIIG: auto-answered boot prompt {} with option {}", prompt, answer);
}
