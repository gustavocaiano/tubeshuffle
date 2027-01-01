import type { Metadata } from "next";
import Link from "next/link";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Navbar } from "@/components/layouts/Navbar";
import { Footer } from "@/components/layouts/Footer";
import { FaqAccordion } from "@/components/FaqAccordion";
import { siteURL } from "@/lib/site";
import {
  ArrowRight,
  CheckCircle2,
  CircleOff,
  Database,
  Github,
  Headphones,
  HelpCircle,
  ListMusic,
  LockKeyhole,
  Music2,
  Play,
  ShieldCheck,
  Shuffle,
  Sparkles,
} from "lucide-react";

export const metadata: Metadata = {
  title: "TubeShuffle — A Better YouTube Playlist Shuffle",
  description:
    "Import a public YouTube playlist, build smoother energy-flow queues, and get daily song suggestions for long listening sessions.",
  alternates: {
    canonical: "/",
  },
};

const faqs = [
  {
    question: "Why does YouTube shuffle play the same songs?",
    answer:
      "Large YouTube playlists can feel repetitive because the player often works from a loaded window of items instead of giving every video the same chance. TubeShuffle builds a fresh queue from the whole playlist before you listen.",
  },
  {
    question: "What is Normal Shuffle?",
    answer:
      "Normal Shuffle gives every video an equal chance to land anywhere in the queue.",
  },
  {
    question: "What is Smart Shuffle?",
    answer:
      "Smart Shuffle builds a queue that moves through similar energies with smoother transitions, so the playlist feels more like a set than a pile of tracks.",
  },
  {
    question: "What are Daily Suggestions?",
    answer:
      "Each playlist gets five fresh finds each day, shaped around the music already in that playlist.",
  },
  {
    question: "Does TubeShuffle store my playlists on a server?",
    answer:
      "Your playlist contents and history stay in this browser. You can separately save playlist links to the configured owner's account.",
  },
  {
    question: "Can it play YouTube audio only?",
    answer:
      "Focus mode gives you a calmer player, but TubeShuffle still plays through YouTube.",
  },
  {
    question: "Does it work with private playlists or Liked Videos?",
    answer:
      "TubeShuffle imports public playlists only. The current browser import uses the configured owner's Google sign-in; it does not import private playlists or Liked Videos.",
  },
];

const bentoFeatures = [
  {
    icon: ShieldCheck,
    title: "Your local library",
    description:
      "Playlist contents and history stay in your browser. Import currently uses the configured owner's sign-in.",
    className: "md:col-span-2",
    visual: "privacy",
  },
  {
    icon: Sparkles,
    title: "Smart energy flow",
    description:
      "Normal stays pure random. Smart groups nearby moods and moves the queue through smoother energy waves.",
    className: "",
    visual: "modes",
  },
  {
    icon: Music2,
    title: "Daily suggestions",
    description:
      "Five fresh YouTube finds for each playlist, refreshed daily.",
    className: "",
    visual: "suggestions",
  },
  {
    icon: Headphones,
    title: "Audio focus",
    description:
      "Cover the video render with a calm listening screen when you want less visual noise.",
    className: "",
    visual: "focus",
  },
  {
    icon: ListMusic,
    title: "Queue you can fix",
    description:
      "Jump to a track, move it up, play it next, or remove it without rebuilding the whole queue.",
    className: "md:col-span-2",
    visual: "queue",
  },
];

const antiSaas = [
  "Library stored locally",
  "No subscription prompt",
  "No full-library cloud sync",
  "No fake music magic",
];

const steps = [
  {
    label: "Paste",
    title: "Drop in a playlist URL",
    description: "Use a public YouTube playlist link or ID with the configured owner's sign-in.",
  },
  {
    label: "Import",
    title: "Bring the tracks in",
    description: "TubeShuffle loads the available songs into a queue you control.",
  },
  {
    label: "Listen",
    title: "Shuffle with a flow",
    description: "Use Normal, Smart energy flow, or scroll for daily suggestions.",
  },
];

function HeroPlayerMock() {
  const queue = [
    { title: "Midnight Tape — Side A", meta: "03:42" },
    { title: "Rain on Neon Glass", meta: "04:18" },
    { title: "Cab Ride Interlude", meta: "02:55" },
  ];

  return (
    <div className="relative mx-auto mt-14 max-w-5xl">
      <div className="absolute -inset-6 rounded-[3rem] bg-white/10 blur-3xl" />
      <div className="relative overflow-hidden rounded-[2rem] border border-white/15 bg-white/[0.07] p-4 shadow-2xl shadow-black/50 backdrop-blur-xl md:p-5">
        <div className="grid gap-4 lg:grid-cols-[1.1fr_0.9fr]">
          <div className="relative min-h-[330px] overflow-hidden rounded-[1.5rem] border border-white/10 bg-[#12110f] p-6">
            <div className="absolute inset-0 bg-[radial-gradient(circle_at_35%_20%,rgba(255,255,255,0.16),transparent_28%),radial-gradient(circle_at_70%_80%,rgba(245,158,11,0.22),transparent_30%)]" />
            <div className="relative flex h-full flex-col justify-between">
              <div className="flex items-center justify-between">
                <Badge className="border-white/15 bg-white/10 text-white hover:bg-white/10">
                  Audio focus
                </Badge>
                <div className="flex gap-1.5">
                  <span className="h-2 w-2 rounded-full bg-red-400" />
                  <span className="h-2 w-2 rounded-full bg-amber-300" />
                  <span className="h-2 w-2 rounded-full bg-emerald-300" />
                </div>
              </div>

              <div className="space-y-5">
                <div className="flex h-24 w-24 items-center justify-center rounded-[1.75rem] border border-white/10 bg-white/10 shadow-2xl shadow-black/40">
                  <Headphones className="h-10 w-10 text-white" />
                </div>
                <div>
                  <p className="text-xs font-semibold uppercase tracking-[0.28em] text-white/45">
                    Playing
                  </p>
                  <h3 className="mt-2 text-3xl font-black tracking-tight text-white md:text-5xl">
                    A better queue.
                  </h3>
                </div>
                <div className="flex items-center gap-3">
                  <div className="flex h-12 w-12 items-center justify-center rounded-full bg-white text-black">
                    <Play className="ml-0.5 h-5 w-5 fill-current" />
                  </div>
                  <div className="h-2 flex-1 overflow-hidden rounded-full bg-white/10">
                    <div className="h-full w-2/3 rounded-full bg-white" />
                  </div>
                </div>
              </div>
            </div>
          </div>

          <div className="rounded-[1.5rem] border border-white/10 bg-black/20 p-4">
            <div className="mb-4 flex items-center justify-between">
              <div>
                <p className="text-sm font-semibold text-white">Upcoming queue</p>
                <p className="text-xs text-white/50">3 of 128 imported videos</p>
              </div>
              <Shuffle className="h-5 w-5 text-white/60" />
            </div>
            <div className="space-y-2">
              {queue.map((item, index) => (
                <div
                  key={item.title}
                  className="group flex items-center gap-3 rounded-2xl border border-white/10 bg-white/[0.05] p-3 transition-colors hover:bg-white/[0.09]"
                >
                  <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-white/10 text-sm font-bold text-white">
                    {index + 1}
                  </div>
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-medium text-white">
                      {item.title}
                    </p>
                    <p className="text-xs text-white/45">{item.meta}</p>
                  </div>
                  <div className="h-7 w-1 rounded-full bg-white/20 transition-colors group-hover:bg-white" />
                </div>
              ))}
            </div>
            <div className="mt-4 grid grid-cols-3 gap-2 text-xs text-white/60">
              <div className="rounded-2xl bg-white/[0.06] p-3">
                <p className="text-lg font-black text-white">Normal</p>
                <p>Pure random</p>
              </div>
              <div className="rounded-2xl bg-white/[0.06] p-3">
                <p className="text-lg font-black text-white">Smart</p>
                <p>Energy flow</p>
              </div>
              <div className="rounded-2xl bg-white/[0.06] p-3">
                <p className="text-lg font-black text-white">Daily</p>
                <p>Fresh finds</p>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

function BentoVisual({ visual }: { visual: string }) {
  if (visual === "queue") {
    return (
      <div className="mt-6 space-y-2">
        {["Play next", "Move up", "Remove"].map((action, index) => (
          <div
            key={action}
            className="flex items-center justify-between rounded-2xl border border-white/10 bg-white/[0.05] p-3"
          >
            <span className="text-sm text-white/80">{action}</span>
            <span className="rounded-full bg-white/10 px-2 py-1 font-mono text-xs text-white/50">
              0{index + 1}
            </span>
          </div>
        ))}
      </div>
    );
  }

  if (visual === "privacy") {
    return (
      <div className="mt-8 grid grid-cols-3 gap-3 text-center">
        <div className="rounded-2xl border border-white/10 bg-white/[0.05] p-4">
          <Database className="mx-auto h-6 w-6 text-emerald-300" />
          <p className="mt-2 text-xs text-white/55">Your library</p>
        </div>
        <div className="flex items-center justify-center">
          <CircleOff className="h-7 w-7 text-white/35" />
        </div>
        <div className="rounded-2xl border border-white/10 bg-white/[0.05] p-4">
          <LockKeyhole className="mx-auto h-6 w-6 text-amber-200" />
          <p className="mt-2 text-xs text-white/55">No cloud library</p>
        </div>
      </div>
    );
  }

  if (visual === "focus") {
    return (
      <div className="mt-8 rounded-3xl border border-white/10 bg-[#0d0d0b] p-4">
        <div className="flex items-center gap-3 rounded-2xl bg-white/[0.06] p-3">
          <Headphones className="h-8 w-8 text-white" />
          <div>
            <p className="text-sm font-semibold text-white">Video covered</p>
            <p className="text-xs text-white/45">Audio-style interface</p>
          </div>
        </div>
      </div>
    );
  }

  if (visual === "suggestions") {
    return (
      <div className="mt-8 space-y-2">
        {["Fresh find 01", "Fresh find 02", "Fresh find 03", "Fresh find 04", "Fresh find 05"].map((title, index) => (
          <div
            key={title}
            className="flex items-center gap-3 rounded-2xl border border-amber-200/10 bg-amber-200/[0.06] p-3"
          >
            <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-amber-200/15 text-xs font-black text-amber-100">
              {index + 1}
            </div>
            <div className="min-w-0 flex-1">
              <p className="truncate text-sm font-semibold text-white">{title}</p>
              <p className="text-xs text-white/45">Fresh for today</p>
            </div>
          </div>
        ))}
      </div>
    );
  }

  return (
    <div className="mt-8 flex h-28 items-end gap-2">
      {[64, 36, 82, 48, 70].map((height, index) => (
        <div
          key={index}
          className="w-full rounded-t-2xl bg-white/15 transition-all duration-500 group-hover:bg-white/30"
          style={{ height: `${height}%` }}
        />
      ))}
    </div>
  );
}

export default function HomePage() {
  const getStartedHref = "/dashboard";

  return (
    <div className="flex min-h-screen flex-col">
      <Navbar />

      <main className="flex-1 overflow-hidden bg-[#080807] text-white">
        <section className="relative border-b border-white/10">
          <div className="absolute inset-0 bg-[radial-gradient(circle_at_50%_0%,rgba(255,255,255,0.16),transparent_26rem),radial-gradient(circle_at_20%_30%,rgba(245,158,11,0.16),transparent_28rem),linear-gradient(180deg,rgba(255,255,255,0.04),transparent)]" />
          <div className="container relative mx-auto px-4 py-20 md:py-28">
            <div className="mx-auto max-w-4xl text-center">
              <Badge className="mb-6 border-white/15 bg-white/10 px-4 py-1.5 text-white hover:bg-white/10">
                Better YouTube playlist listening
              </Badge>
              <h1 className="text-balance text-5xl font-black tracking-[-0.07em] text-white md:text-7xl lg:text-8xl">
                Stop hearing the same first twenty songs.
              </h1>
              <p className="mx-auto mt-6 max-w-2xl text-pretty text-lg leading-8 text-white/65 md:text-xl">
                Import a public YouTube playlist, shuffle the entire available
                queue, move through smoother energy arcs, and find five
                fresh suggestions for each playlist every day.
              </p>
              <div className="mt-8 flex flex-col items-center justify-center gap-3 sm:flex-row">
                <Link href={getStartedHref}>
                  <Button
                    size="lg"
                    className="min-w-[220px] rounded-full bg-white text-black hover:bg-white/90"
                  >
                    Open the app
                    <ArrowRight className="ml-2 h-4 w-4" />
                  </Button>
                </Link>
                <a href="#how-it-works">
                  <Button
                    size="lg"
                    variant="outline"
                    className="rounded-full border-white/20 bg-white/5 text-white hover:bg-white/10 hover:text-white"
                  >
                    See how it works
                  </Button>
                </a>
              </div>
              <Link
                href="/macos"
                className="mt-4 inline-flex min-h-11 items-center gap-2 rounded-lg px-2 text-sm text-white/70 underline decoration-white/30 underline-offset-4 transition-colors hover:text-white focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-white"
              >
                Meet TubeShuffle for macOS
                <ArrowRight aria-hidden="true" className="size-4" />
              </Link>
              <p className="mt-4 text-sm text-white/45">
                Free. No login. Built for long sessions.
              </p>
              <p className="mt-1 flex flex-wrap items-center justify-center gap-x-2 text-sm text-white/55">
                <span>Open source &middot; MIT licensed</span>
                <a
                  href="https://github.com/gustavocaiano/tubeshuffle"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex min-h-11 items-center gap-2 rounded-lg px-2 text-white/75 underline decoration-white/25 underline-offset-4 transition-colors hover:text-white hover:decoration-white/75 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white/75"
                >
                  <Github aria-hidden="true" className="h-4 w-4" strokeWidth={1.5} />
                  View source
                  <span className="sr-only"> (opens in a new tab)</span>
                </a>
              </p>
            </div>

            <HeroPlayerMock />
          </div>
        </section>

        <section className="border-b border-white/10 py-8">
          <div className="container mx-auto grid gap-3 px-4 sm:grid-cols-2 lg:grid-cols-4">
            {antiSaas.map((item) => (
              <div
                key={item}
                className="flex items-center gap-3 rounded-full border border-white/10 bg-white/[0.04] px-4 py-3 font-mono text-sm text-white/65"
              >
                <CheckCircle2 className="h-4 w-4 text-emerald-300" />
                {item}
              </div>
            ))}
          </div>
        </section>

        <section className="container mx-auto px-4 py-20 md:py-28">
          <div className="mb-12 max-w-3xl">
            <p className="text-sm font-semibold uppercase tracking-[0.3em] text-white/35">
              Built like a music tool
            </p>
            <h2 className="mt-4 text-4xl font-black tracking-tight md:text-6xl">
              Less SaaS dashboard. More listening room.
            </h2>
          </div>

          <div className="grid gap-4 md:grid-cols-3">
            {bentoFeatures.map((feature) => (
              <div
                key={feature.title}
                className={`group min-h-[280px] rounded-[2rem] border border-white/10 bg-white/[0.045] p-6 shadow-2xl shadow-black/20 transition-all duration-500 hover:-translate-y-1 hover:border-white/25 hover:bg-white/[0.07] ${feature.className}`}
              >
                <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-white/10 text-white transition-transform duration-500 group-hover:scale-110">
                  <feature.icon className="h-6 w-6" />
                </div>
                <h3 className="mt-6 text-2xl font-black tracking-tight text-white">
                  {feature.title}
                </h3>
                <p className="mt-3 max-w-xl text-sm leading-6 text-white/60">
                  {feature.description}
                </p>
                <BentoVisual visual={feature.visual} />
              </div>
            ))}
          </div>
        </section>

        <section id="how-it-works" className="border-y border-white/10 bg-white/[0.03] py-20">
          <div className="container mx-auto px-4">
            <div className="mx-auto max-w-3xl text-center">
              <Badge className="border-white/15 bg-white/10 text-white hover:bg-white/10">
                Three steps
              </Badge>
              <h2 className="mt-5 text-4xl font-black tracking-tight md:text-5xl">
                From YouTube URL to better queue.
              </h2>
            </div>
            <div className="mt-12 grid gap-4 md:grid-cols-3">
              {steps.map((step) => (
                <div
                  key={step.label}
                  className="rounded-[2rem] border border-white/10 bg-[#11100e] p-6"
                >
                  <div className="mb-8 inline-flex rounded-full bg-white text-black px-3 py-1 font-mono text-xs font-bold">
                    {step.label}
                  </div>
                  <h3 className="text-2xl font-black tracking-tight">{step.title}</h3>
                  <p className="mt-3 text-sm leading-6 text-white/60">
                    {step.description}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </section>

        <section className="container mx-auto px-4 py-20 md:py-28">
          <div className="grid gap-8 lg:grid-cols-[0.8fr_1.2fr] lg:items-center">
            <div>
              <p className="text-sm font-semibold uppercase tracking-[0.3em] text-white/35">
                Honest controls
              </p>
              <h2 className="mt-4 text-4xl font-black tracking-tight md:text-5xl">
                Normal when you want chance. Smart when you want a wave.
              </h2>
              <p className="mt-5 text-white/60">
                TubeShuffle keeps the choices simple: pure random when you want
                chaos, Smart when you want flow, and Daily when you want fresh
                music to explore.
              </p>
            </div>
            <div className="grid gap-4 sm:grid-cols-3">
              <div className="rounded-[2rem] border border-white/10 bg-white/[0.05] p-6">
                <Shuffle className="h-8 w-8 text-white" />
                <h3 className="mt-6 text-3xl font-black">Normal</h3>
                <p className="mt-2 text-sm text-white/60">
                  A clean random queue.
                </p>
              </div>
              <div className="rounded-[2rem] border border-white/10 bg-white/[0.05] p-6">
                <Sparkles className="h-8 w-8 text-amber-200" />
                <h3 className="mt-6 text-3xl font-black">Smart</h3>
                <p className="mt-2 text-sm text-white/60">
                  Moves through similar energies.
                </p>
              </div>
              <div className="rounded-[2rem] border border-white/10 bg-white/[0.05] p-6">
                <Music2 className="h-8 w-8 text-emerald-200" />
                <h3 className="mt-6 text-3xl font-black">Daily</h3>
                <p className="mt-2 text-sm text-white/60">
                  Five fresh YouTube finds for each playlist every day.
                </p>
              </div>
            </div>
          </div>
        </section>

        <section className="border-y border-white/10 bg-[#11100e] py-20">
          <div className="container mx-auto px-4">
            <div className="mx-auto max-w-3xl text-center">
              <HelpCircle className="mx-auto mb-5 h-9 w-9 text-white/55" />
              <h2 className="text-4xl font-black tracking-tight md:text-5xl">
                Questions before you shuffle?
              </h2>
              <p className="mt-4 text-white/55">
                The useful details: what the modes do, how listening works, and
                what kind of playlists fit best.
              </p>
            </div>
            <div className="mx-auto mt-10 max-w-3xl rounded-[2rem] border border-white/10 bg-white/[0.04] p-4 md:p-6">
              <FaqAccordion faqs={faqs} />
            </div>
          </div>
        </section>

        <section className="container mx-auto px-4 py-20 text-center md:py-28">
          <div className="mx-auto max-w-2xl rounded-[2.5rem] border border-white/10 bg-white/[0.06] p-8 shadow-2xl shadow-black/30 md:p-12">
            <Music2 className="mx-auto mb-5 h-12 w-12 text-white" />
            <h2 className="text-4xl font-black tracking-tight md:text-5xl">
              Bring one playlist. Leave with a better queue.
            </h2>
            <p className="mt-4 text-white/60">
              Open the dashboard, import a public playlist, and turn it into a
              better listening session.
            </p>
            <Link href={getStartedHref} className="mt-8 inline-block">
              <Button
                size="lg"
                className="rounded-full bg-white text-black hover:bg-white/90"
              >
                Start shuffling
                <ArrowRight className="ml-2 h-4 w-4" />
              </Button>
            </Link>
          </div>
        </section>
      </main>

      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{
          __html: JSON.stringify([
            {
              "@context": "https://schema.org",
              "@type": "WebApplication",
              name: "TubeShuffle",
              url: siteURL.href,
              description:
                "Local-first YouTube playlist shuffler with Normal queues, Smart energy flow, and daily suggestions.",
              applicationCategory: "MultimediaApplication",
              operatingSystem: "Any",
              offers: {
                "@type": "Offer",
                price: "0",
                priceCurrency: "USD",
                description: "Free YouTube playlist shuffler",
              },
            },
            {
              "@context": "https://schema.org",
              "@type": "FAQPage",
              mainEntity: faqs.map((faq) => ({
                "@type": "Question",
                name: faq.question,
                acceptedAnswer: {
                  "@type": "Answer",
                  text: faq.answer,
                },
              })),
            },
          ]),
        }}
      />

      <Footer />
    </div>
  );
}
