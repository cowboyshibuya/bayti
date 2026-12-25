import { en } from "./en";
import { fr } from "./fr";

export type Lang = "en" | "fr";
export const copy = { en, fr };
export const repo = "https://github.com/cowboyshibuya/bayti";
export const author = { name: "@cowboyshibuya", url: "https://x.com/cowboyshibuya" };
export const languages = { en: "English", fr: "Français" };
/** The address of a page in a language: English at the root, French under /fr. */
export const url = (lang: Lang, page = "") => `${lang === "fr" ? "/fr" : ""}/${page}`;
