"use server";
import { del, put } from "@vercel/blob";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { REF, isRef } from "../../partners/refs";
import { ownerSignedIn } from "../auth";

// The Affiliates page's buttons. Every one checks the owner's login again (the browser sends it with each request).

function back(form: FormData, problem?: string): never {
  const month = String(form.get("month") ?? "");
  const query = new URLSearchParams();
  if (/^\d{4}-\d{2}$/.test(month)) query.set("month", month);
  if (problem) query.set("problem", problem);
  redirect(`/dashboard/affiliates${query.size ? `?${query}` : ""}`);
}

async function guard() {
  if (!ownerSignedIn((await headers()).get("authorization"))) throw new Error("Not allowed");
}

async function save(pathname: string) {
  // A private store, or else a public one (the file only says "1"; nothing links to it).
  try {
    await put(pathname, "1", { access: "private", addRandomSuffix: false, allowOverwrite: true });
  } catch {
    await put(pathname, "1", { access: "public", addRandomSuffix: false, allowOverwrite: true });
  }
}

export async function addPartner(form: FormData) {
  await guard();
  const ref = String(form.get("ref") ?? "").trim().toLowerCase();
  if (!REF.test(ref)) back(form, `"${ref}" can't be a partner name: use lowercase letters, digits, - or _ (no spaces or accents).`);
  if (!isRef(ref)) back(form, `"${ref}" is the name of one of the website's own pages. Pick another name.`);
  await save(`partners/ref/${ref}`);
  back(form);
}

export async function removePartner(form: FormData) {
  await guard();
  const ref = String(form.get("ref") ?? "");
  if (REF.test(ref)) await del(`partners/ref/${ref}`); // (payouts already sent stay on record)
  back(form);
}

export async function recordPayout(form: FormData) {
  await guard();
  const ref = String(form.get("ref") ?? "");
  const dollars = Number(String(form.get("amount") ?? "").replace(",", ".").replace(/[$\s]/g, ""));
  const cents = Math.round(dollars * 100);
  if (REF.test(ref) && Number.isFinite(cents) && cents > 0 && cents < 10_000_000) {
    await save(`partners/pay/${ref}/${Date.now()}_${cents}`);
  }
  back(form);
}

export async function deletePayout(form: FormData) {
  await guard();
  const pathname = String(form.get("pathname") ?? "");
  if (/^partners\/pay\/[a-z0-9_-]{1,32}\/\d+_\d+$/.test(pathname)) await del(pathname);
  back(form);
}
