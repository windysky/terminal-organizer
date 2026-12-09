using System;

namespace TerminalOrganizer.Core.Attention
{
    /// <summary>
    /// t28 (owner request 2026-12-08): the kind-scoped color of the bright overlay ring.
    /// Kind "locate" (the Atlas sessionboard just brought this terminal to the front) paints
    /// the red LocateRingColorRgb; ask, info, stop, absent and any unknown kind keep the
    /// amber RingColorRgb exactly as before. The steady dim ring is unaffected: a locate
    /// ring never goes steady. Ordinal match, the same closed-token rule as the controller.
    /// </summary>
    public static class AttentionRingStyle
    {
        /// <summary>The bright ring color for one attention kind: locate → LocateRingColorRgb
        /// (red); every other value, null included → RingColorRgb (amber).</summary>
        public static int RingColorRgbForKind(string kind)
        {
            if (string.Equals(kind, "locate", StringComparison.Ordinal))
            {
                return AttentionConstants.LocateRingColorRgb;
            }
            return AttentionConstants.RingColorRgb;
        }
    }
}
