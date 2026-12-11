"use client";

import { useEffect } from "react";
import { shareLink } from "@/lib/share-link";
import { SITE_URL } from "@/lib/site-config";

export const SHARE_LINK_SYMBOL_ID = "sl";
export const SHARE_CHECK_SYMBOL_ID = "sc";

/** Single delegated click listener for all server-rendered changelog share buttons. */
export function ChangelogShareHandler() {
  useEffect(() => {
    const timers = new Map<HTMLButtonElement, number>();

    const resetButton = (button: HTMLButtonElement, version: string, statusEl: HTMLElement | null) => {
      const label = `Share ${version}`;
      button.setAttribute("aria-label", label);
      button.setAttribute("title", label);
      const useEl = button.querySelector("use");
      if (useEl) useEl.setAttribute("href", `#${SHARE_LINK_SYMBOL_ID}`);
      if (statusEl) statusEl.textContent = "";
      timers.delete(button);
    };

    const onClick = (event: MouseEvent) => {
      const target = event.target instanceof Element ? event.target.closest("button[data-share]") : null;
      if (!(target instanceof HTMLButtonElement)) return;
      const slug = target.dataset.share;
      const version = target.dataset.v;
      if (!slug || !version) return;

      const url = `${SITE_URL}/changelog/${slug}`;
      void shareLink(navigator, { title: `Prism ${version}`, url }).then((outcome) => {
        if (outcome !== "copied" && outcome !== "failed") return;
        const message = outcome === "copied" ? "Link copied" : "Couldn't copy the link";
        target.setAttribute("aria-label", message);
        target.setAttribute("title", message);
        if (outcome === "copied") {
          const useEl = target.querySelector("use");
          if (useEl) useEl.setAttribute("href", `#${SHARE_CHECK_SYMBOL_ID}`);
        }
        const statusEl = target.nextElementSibling instanceof HTMLElement && target.nextElementSibling.getAttribute("role") === "status"
          ? target.nextElementSibling
          : null;
        if (statusEl) statusEl.textContent = message;

        const existingTimer = timers.get(target);
        if (existingTimer !== undefined) window.clearTimeout(existingTimer);
        timers.set(target, window.setTimeout(() => resetButton(target, version, statusEl), 2000));
      });
    };

    document.addEventListener("click", onClick);
    return () => {
      document.removeEventListener("click", onClick);
      for (const timer of timers.values()) window.clearTimeout(timer);
      timers.clear();
    };
  }, []);

  return null;
}
