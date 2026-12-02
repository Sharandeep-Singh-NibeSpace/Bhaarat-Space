"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import BgVideo from "./BgVideo";
import { publicPath } from "@/lib/publicPath";

const NAV_LINKS = [
  { label: "Home", href: "/" },
  { label: "About Us", href: "/about" },
  { label: "Our Solution", href: "/#solution" },
  { label: "Constellation", href: "/#sensors" },
  { label: "Image Analytics", href: "/image-analytics" },
  // { label: "Test", href: "/test" },
];

export default function NavBar() {
  const [open, setOpen] = useState(false);
  const pathname = usePathname();
  const isGalaxyPage = pathname === "/test" || pathname === "/about";

  useEffect(() => {
    setOpen(false);
  }, [pathname]);

  return (
    <header className="sticky top-0 z-50">
      {/* Background Video — hidden on galaxy pages so the scene shows through */}
      {!isGalaxyPage && (
        <BgVideo
          className="absolute inset-0 w-full h-full object-cover -z-10"
          src="/videos/test2.mp4"
          poster="/videos/posters/test2.jpg"
          priority
        />
      )}

      {/* Top Bar */}
      <div className="relative max-w-7xl mx-auto flex items-center justify-between gap-3 px-4 sm:px-8 py-3 sm:py-4">
        {/* Logo */}
        <Link href="/" className="shrink-0">
          <img
            src={publicPath("/images/Bharat Space2.svg")}
            className="h-10 sm:h-[90px] w-auto"
            style={{ marginTop: "-16%", marginBottom: "-15%" }}
            alt="Bharat Space Logo"
          />
        </Link>

        {/* Desktop Navigation */}
        <nav className="hidden lg:flex items-center gap-8 text-[15px] text-white drop-shadow-md">
          {NAV_LINKS.map((link) => {
            const active = pathname === link.href;
            return (
              <Link
                key={link.label}
                href={link.href}
                className={`transition-colors hover:text-white ${
                  active ? "text-white" : "text-slate-200"
                }`}
              >
                {link.label}
              </Link>
            );
          })}
        </nav>

        {/* Desktop CTA — hide below lg so it doesn't crowd mobile/tablet header */}
        <Link
          href="/contact"
          className="hidden lg:inline-flex transition-colors text-white text-[15px] font-semibold px-5 py-2.5 rounded-md hover:bg-white/10"
        >
          Contact Us
        </Link>

        {/* Mobile Menu Button */}
        <button
          type="button"
          className="lg:hidden text-white p-2 drop-shadow-md"
          onClick={() => setOpen(!open)}
          aria-label={open ? "Close navigation" : "Open navigation"}
          aria-expanded={open}
        >
          {open ? (
            <svg
              width="28"
              height="28"
              fill="none"
              stroke="currentColor"
              strokeWidth="2.5"
              viewBox="0 0 24 24"
            >
              <path d="M6 6l12 12M18 6L6 18" strokeLinecap="round" />
            </svg>
          ) : (
            <svg
              width="28"
              height="28"
              fill="none"
              stroke="currentColor"
              strokeWidth="2.5"
              viewBox="0 0 24 24"
            >
              <path d="M4 6h16M4 12h16M4 18h16" strokeLinecap="round" />
            </svg>
          )}
        </button>
      </div>

      {/* Mobile Menu */}
      {open && (
        <div className="lg:hidden relative bg-black/70 backdrop-blur-md">
          <div className="px-5 py-5 flex flex-col gap-1 text-base sm:text-lg text-white">
            {NAV_LINKS.map((link) => (
              <Link
                key={link.label}
                href={link.href}
                className="hover:text-sky-400 py-3 transition-colors"
                onClick={() => setOpen(false)}
              >
                {link.label}
              </Link>
            ))}
            <Link
              href="/contact"
              className="bg-sky-600 hover:bg-sky-500 text-white font-semibold py-3 px-6 rounded-md text-center mt-3"
              onClick={() => setOpen(false)}
            >
              Contact Us
            </Link>
          </div>
        </div>
      )}
    </header>
  );
}
