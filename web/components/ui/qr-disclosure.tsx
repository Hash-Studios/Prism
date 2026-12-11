"use client";

import { useEffect, useId, useRef, useState, type ReactNode } from "react";

function QrCodeIcon() {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className="w-5 h-5"
      aria-hidden="true"
    >
      <rect width="5" height="5" x="3" y="3" rx="1" />
      <rect width="5" height="5" x="16" y="3" rx="1" />
      <rect width="5" height="5" x="3" y="16" rx="1" />
      <path d="M21 16h-3a2 2 0 0 0-2 2v3" />
      <path d="M21 21v.01" />
      <path d="M12 7v3a2 2 0 0 1-2 2H7" />
      <path d="M3 12h.01" />
      <path d="M12 3h.01" />
      <path d="M12 16v.01" />
      <path d="M16 12h1" />
      <path d="M21 12v.01" />
      <path d="M12 21v-1" />
    </svg>
  );
}

export function QrDisclosure({ children, className }: { children: ReactNode; className?: string }) {
  const [expanded, setExpanded] = useState(false);
  const panelId = useId();
  const root = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!expanded) return;
    root.current?.dispatchEvent(new CustomEvent("prism:qr-revealed", { bubbles: true }));
    const outside = (event: PointerEvent) => {
      if (event.target instanceof Node && !root.current?.contains(event.target)) setExpanded(false);
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key === "Escape") setExpanded(false);
    };
    document.addEventListener("pointerdown", outside);
    document.addEventListener("keydown", escape);
    return () => {
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("keydown", escape);
    };
  }, [expanded]);

  return (
    <div ref={root} className="relative inline-block" data-analytics-qr
      onPointerEnter={(event) => {
        if (event.pointerType === "mouse") setExpanded(true);
      }}
      onPointerLeave={(event) => {
        if (event.pointerType === "mouse") setExpanded(false);
      }}>
      <button type="button" className={className} aria-expanded={expanded} aria-controls={panelId}
        onClick={() => setExpanded((value) => !value)}>
        <QrCodeIcon />
        Scan QR Code
      </button>
      <div id={panelId} hidden={!expanded} role="region" aria-label="Scan to download Prism for Android"
        className="absolute bottom-full left-1/2 -translate-x-1/2 min-w-full pb-3 z-50">
        <div className="mx-auto w-max bg-white rounded-2xl shadow-xl p-2">
          {children}
        </div>
      </div>
    </div>
  );
}
