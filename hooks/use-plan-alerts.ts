"use client";

import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";

// Tells someone who has the plan open in a background tab that it moved on:
// the tab title gains a line, and with permission the browser shows a
// notification. Realtime already brings the change; this only says so.
// ponytail: alive only while a tab is open. Email/web-push need a provider
// key (owner item) and a service worker; add them when there are users.
const noSubscribe = () => () => {};

export type AlertKey = "pool" | "final" | "decided" | null;

export function alertText(prev: AlertKey, next: AlertKey, title: string, winner: string | null): string | null {
  if (!prev || prev === next) return null;
  if (next === "final") return `The final round is open: ${title}`;
  if (next === "decided") return winner ? `Decided: ${winner}` : `Decided: ${title}`;
  return null;
}

export function usePlanAlerts(key: AlertKey, title: string, winner: string | null) {
  const prev = useRef<AlertKey>(null);
  const baseTitle = useRef<string | null>(null);
  // Server and first client render agree on "unsupported"; `asked` re-reads after a prompt.
  const [, setAsked] = useState(0);
  const permission = useSyncExternalStore(
    noSubscribe, // React re-reads the snapshot every render; setAsked causes one
    () => ("Notification" in window ? Notification.permission : "unsupported"),
    () => "unsupported" as const,
  );

  useEffect(() => {
    const text = alertText(prev.current, key, title, winner);
    prev.current = key;
    if (!text || !document.hidden) return;
    baseTitle.current ??= document.title;
    document.title = `• ${text}`;
    if (permission === "granted") {
      try { new Notification("Planind", { body: text, tag: "plan-moved" }); } catch { /* some mobile browsers only allow it from a service worker */ }
    }
  }, [key, title, winner, permission]);

  useEffect(() => {
    const restore = () => {
      if (!document.hidden && baseTitle.current) { document.title = baseTitle.current; baseTitle.current = null; }
    };
    document.addEventListener("visibilitychange", restore);
    return () => document.removeEventListener("visibilitychange", restore);
  }, []);

  const ask = useCallback(async () => {
    if (!("Notification" in window)) return;
    await Notification.requestPermission();
    setAsked((n) => n + 1);
  }, []);

  return { canAsk: permission === "default", ask };
}
