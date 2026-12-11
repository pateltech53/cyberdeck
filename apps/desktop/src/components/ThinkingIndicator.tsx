import { SiriWave, type SiriWaveVariant } from "@/components/ui/siri-wave";
import { cn } from "@/lib/utils";

/**
 * The assistant's loading state, drawn with Siri Wave: a dark orb (like Berry's
 * visor) with the fluid dots merging and scattering inside it.
 * Rendered at the screen's pixel density so the dots stay sharp at small sizes.
 */
export function ThinkingOrb({
  variant = "fluid-dots",
  size = 36,
  className,
}: {
  variant?: SiriWaveVariant;
  size?: number;
  className?: string;
}) {
  const dpr = Math.min(typeof window === "undefined" ? 1 : window.devicePixelRatio || 1, 2);
  return (
    <SiriWave
      variant={variant}
      size={size}
      renderScale={dpr}
      aria-hidden
      className={cn("shrink-0 rounded-full ring-1 ring-white/10 shadow-[0_0_18px_-2px_rgb(236_60_99/0.45)]", className)}
    />
  );
}
