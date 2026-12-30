// The terms of service — emptied on purpose (Dec 2026). The maintainer is rewriting the
// rules before launch: build the best version first, then write the terms for each market
// it opens in. The old draft is in git history. Both app stores need a terms page before
// publishing, so this route stays (linked from You and readable past the age gate).
import type { Metadata } from "next";
import Link from "next/link";

export const metadata: Metadata = {
  title: "Terms", // bare — the root template brands it
  description: "brewdiary's terms are being rewritten before launch.",
};

export default function TermsPage() {
  return (
    // age-exempt: readable without passing the age gate — see lib/age.ts.
    <main className="age-exempt mx-auto max-w-2xl px-5 py-12 sm:py-16">
      <Link href="/" className="text-sm text-faint transition-colors hover:text-ink">
        ← brewdiary
      </Link>
      <h1 className="mt-6 font-display text-4xl leading-tight tracking-tight text-ink">Terms</h1>
      <p className="mt-6 text-[15px] leading-relaxed text-muted">
        We&apos;re rewriting our terms before launch. Your diary is still yours, and how we handle your data is on the{" "}
        <Link href="/privacy" className="text-accent underline decoration-line-strong underline-offset-4 hover:opacity-80">
          privacy page
        </Link>
        .
      </p>
    </main>
  );
}
