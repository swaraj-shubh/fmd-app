/* Phase 1 rules, ported line by line from the backend (main-websie/server @ bef000c) and the
   backend team's own client (main-websie/client/shared). No DOM here: test-p1.mjs runs these
   against answers recorded from the real API. Each function names its source. */

const P1L = (() => {
  const COUNTRY_CODE = "+91";

  /* client/shared/src/components/PhoneField.tsx */
  function toPhone(mobile) {
    let digits = String(mobile).replace(/\D/g, "");
    if (digits.length === 12 && digits.startsWith("91")) digits = digits.slice(2);
    if (digits.length === 11 && digits.startsWith("0")) digits = digits.slice(1);
    return `${COUNTRY_CODE}${digits}`;
  }
  function phoneProblem(mobile) {
    const national = toPhone(mobile).slice(COUNTRY_CODE.length);
    return /^[6-9][0-9]{9}$/.test(national) ? null : "Enter a valid 10-digit Indian mobile number, e.g. 98765 43210.";
  }

  /* client/shared/src/components/PasswordStrength.tsx (server: schemas/auth.py Password) */
  const PASSWORD_RULES = [
    ["8+ characters", (p) => p.length >= 8],
    ["a lowercase letter", (p) => /[a-z]/.test(p)],
    ["an uppercase letter", (p) => /[A-Z]/.test(p)],
    ["a number", (p) => /[0-9]/.test(p)],
    ["a special character", (p) => /[^A-Za-z0-9]/.test(p)],
  ];
  function passwordProblem(p) {
    const missing = PASSWORD_RULES.filter(([, ok]) => !ok(p)).map(([l]) => l);
    return missing.length ? `Password needs ${missing.join(", ")}.` : null;
  }

  /* client/shared/src/identity.ts */
  const emailProblem = (v) => (/^\S+@\S+\.\S+$/.test(String(v).trim()) ? null : "Enter a valid email address.");
  function resolveIdentifier(raw) {
    const value = String(raw).trim();
    if (value.includes("@")) {
      const email = value.toLowerCase();
      return { identifier: email, problem: emailProblem(email) };
    }
    return { identifier: toPhone(value), problem: phoneProblem(value) };
  }

  /* client/shared/src/components/AddressFields.tsx (addressProblem) */
  function addressProblem(a) {
    const parts = [a.address_line1, a.address_line2, a.landmark, a.city, a.state, a.postal_code].map((p) => String(p || ""));
    if (!parts.some((p) => p.trim())) return null;
    const pin = a.country === "IN" ? "PIN code" : "postal code";
    const missing = [["flat / house", a.address_line1], ["city", a.city], ["state", a.state], [pin, a.postal_code]]
      .filter(([, v]) => !String(v || "").trim())
      .map(([l]) => l);
    if (missing.length) return `Add the ${missing.join(", ")} to complete your address, or clear it.`;
    if (a.country === "IN" && !/^[1-9][0-9]{5}$/.test(a.postal_code.trim())) return "Enter a valid 6-digit PIN code.";
    if (a.country !== "IN" && !/^[A-Za-z0-9][A-Za-z0-9 -]{1,9}$/.test(a.postal_code.trim())) return "Enter a valid postal code.";
    return null;
  }

  /* server/app/services/invitation_service.py mask_email */
  const maskEmail = (email) => {
    const [local, domain] = [email.split("@")[0], email.split("@").slice(1).join("@")];
    return `${local.slice(0, 1)}${"*".repeat(Math.max(3, local.length - 1))}@${domain}`;
  };

  /* server/app/services/dentist_ids.py: FMD- D- + 7 random digits + a Damm check digit */
  const DAMM = [
    [0, 3, 1, 7, 5, 9, 8, 6, 4, 2], [7, 0, 9, 2, 1, 5, 4, 8, 6, 3], [4, 2, 0, 6, 8, 7, 1, 3, 5, 9],
    [1, 7, 5, 0, 9, 8, 3, 4, 2, 6], [6, 1, 2, 3, 0, 4, 5, 9, 7, 8], [3, 6, 7, 4, 2, 0, 9, 5, 8, 1],
    [5, 8, 6, 9, 7, 2, 0, 1, 3, 4], [8, 9, 4, 5, 3, 6, 2, 0, 1, 7], [9, 4, 3, 8, 6, 1, 7, 2, 0, 5],
    [2, 5, 8, 1, 4, 3, 6, 7, 9, 0],
  ];
  const damm = (digits) => [...digits].reduce((i, d) => DAMM[i][+d], 0);
  const isValidPublicId = (id) => /^FMD-D-[1-9][0-9]{7}$/.test(id) && damm(id.slice(6)) === 0;
  function newPublicId() {
    const body = String(1000000 + Math.floor(Math.random() * 9000000));
    return `FMD-D-${body}${damm(body)}`;
  }

  /* server/app/core/dental_councils.py normalise_registration_no */
  const normaliseRegNo = (v) => String(v).replace(/[\s\-/._]/g, "").toUpperCase();

  /* server/app/core/degrees.py */
  const cleanCollege = (name) => String(name).replace(/\s+/g, " ").trim().replace(/[\s.,;:\-]+$/, "");
  const MDS_AFTER_BDS_YEARS = 3;
  function yearProblems(degrees, registrationYear, registrationType = "permanent") {
    const problems = [];
    const bds = degrees.find((d) => d.degree === "BDS");
    if (bds) {
      const early = degrees.find((d) => d.degree === "MDS" && d.year < bds.year + MDS_AFTER_BDS_YEARS);
      if (early) {
        problems.push(`Your MDS (${early.year}) must be at least ${MDS_AFTER_BDS_YEARS} years after your BDS (${bds.year}). Check both years of passing.`);
      }
      if (registrationType === "permanent" && registrationYear && bds.year > registrationYear) {
        problems.push(`Your BDS (${bds.year}) can't be after the year you registered with the council (${registrationYear}). Check both years.`);
      }
    }
    return problems;
  }

  /* server/app/services/verification_service.py requirements(), with KYC_PROVIDER=manual as in
     production (deploy/gcp/production.config.env): identity is a photo ID our team checks by hand. */
  function requirements(dp, c, todayIso) {
    const docs = c ? c.documents : [];
    const quals = c ? c.qualifications : [];
    const kinds = new Set(docs.map((d) => d.kind));
    const certified = new Set(docs.filter((d) => d.kind === "degree_certificate").map((d) => d.qualification_id));
    const reqs = [
      { key: "registration", label: "Council, registration number and year", done: !!(dp && dp.council && dp.registration_year) },
      { key: "registration_certificate", label: "Registration certificate", done: kinds.has("registration_certificate") },
      { key: "bds", label: "BDS degree", done: quals.some((q) => q.degree === "BDS") },
      {
        key: "degree_certificates",
        label: "A certificate for every degree you listed",
        done: quals.length > 0 && quals.every((q) => q.carried_over || certified.has(q.id)),
      },
    ];
    if (c) {
      for (const problem of yearProblems(quals, dp ? dp.registration_year : null, c.registration_type)) {
        reqs.push({ key: "degree_years", label: problem, done: false });
      }
    }
    if (c && c.name_differs) reqs.push({ key: "name_change_proof", label: "Proof of name change", done: kinds.has("name_change_proof") });
    if (c && c.registration_valid_until && c.registration_valid_until < todayIso) {
      reqs.push({ key: "renewal_receipt", label: "Registration renewal receipt", done: kinds.has("renewal_receipt") });
    }
    reqs.push({ key: "identity", label: "A photo ID (our team checks it by hand)", done: kinds.has("id_card") });
    return reqs;
  }
  const EDITABLE = ["draft", "needs_info"];
  const canSubmit = (dp, c, todayIso) => !!c && EDITABLE.includes(c.status) && requirements(dp, c, todayIso).every((r) => r.done);

  /* server/app/services/profile_service.py _completeness */
  function completeness(dp, hasPhoto) {
    const checks = [
      ["Profile photo", hasPhoto],
      ["Verified registration", dp.verification_status === "verified"],
      ["About you", !!(dp.about && dp.about.length >= 50)],
      ["Areas of practice", dp.practice_areas.length > 0],
      ["Treatments offered", dp.treatments.length >= 3],
      ["Languages you speak", dp.languages.length > 0],
      ["Experience", dp.experience.length > 0],
    ];
    const done = checks.filter(([, ok]) => ok).length;
    return { percent: Math.round((100 * done) / checks.length), missing: checks.filter(([, ok]) => !ok).map(([n]) => n) };
  }

  /* profile_service.py _experience: only from verified dates */
  function experience(dp, thisYear) {
    if (dp.verification_status !== "verified" || !dp.verified_registration_year) return [null, null];
    const mds = dp.degrees.filter((d) => d.degree === "MDS").map((d) => d.year);
    return [Math.max(thisYear - dp.verified_registration_year, 0), mds.length ? Math.max(thisYear - Math.min(...mds), 0) : null];
  }
  /* client/shared/src/types/providers.ts experienceLine (search card and public profile) */
  function experienceLine(years, specialist) {
    if (years == null) return null;
    const y = (n) => (n === 1 ? "1 year" : `${n} years`);
    const total = years < 1 ? "Less than a year" : y(years);
    return specialist ? `${total} experience · ${specialist} as specialist` : `${total} experience`;
  }
  /* client/main/src/components/profile/ProfileHub.tsx Header (the dentist's own view) */
  function hubExperienceLine(years, specialist) {
    if (years === null) return null;
    return `${years} year${years === 1 ? "" : "s"} experience` + (specialist !== null ? ` (${specialist} as specialist)` : "");
  }

  /* client/shared/src/types/user.ts degreeTitle; client/main/src/components/dentists/parts.tsx drName */
  const degreeTitle = (d) => (d.specialty_name ? `${d.degree} · ${d.specialty_name}` : d.degree);
  const drName = (name) => (/^dr\.?\s/i.test(name) ? name : `Dr. ${name}`);

  /* server/app/core/languages.py search() */
  function fold(text) {
    return String(text).toLowerCase().normalize("NFKD").replace(/\p{M}/gu, "");
  }
  function searchLanguages(all, commonCodes, query, limit = 20) {
    const q = fold(query.trim());
    const common = commonCodes.map((c) => all.find((l) => l[0] === c));
    if (!q) return common.slice(0, limit);
    const rank = (code) => (commonCodes.includes(code) ? commonCodes.indexOf(code) : 999);
    const score = ([code, name, native, aliases]) => {
      if (q === code) return 0;
      let best = null;
      [name, ...(native ? [native] : []), ...aliases].forEach((n, i) => {
        const f = fold(n);
        let s = null;
        if (f.startsWith(q)) s = i === 0 ? 1 : 2;
        else if (f.split(/\s+/).some((w) => w.startsWith(q))) s = 3;
        else if (f.includes(q)) s = 4;
        if (s !== null) best = best === null ? s : Math.min(best, s);
      });
      return best;
    };
    return all
      .map((l) => [score(l), l])
      .filter(([s]) => s !== null)
      .sort((a, b) => a[0] - b[0] || rank(a[1][0]) - rank(b[1][0]) || (a[1][1] < b[1][1] ? -1 : a[1][1] > b[1][1] ? 1 : 0))
      .slice(0, limit)
      .map(([, l]) => l);
  }

  /* server/app/services/dentist_profile_items.py _clean + replace_section limits */
  const SECTION_NAMES = { practice_area: "Areas of practice", treatment: "Treatments offered", award: "Awards and recognitions", membership: "Memberships", experience: "Experience" };
  const ITEM_LIMITS = { treatment: 60, practice_area: 10, award: 30, membership: 30, experience: 30 };
  function itemsProblem(kind, entries, thisYear) {
    if (entries.length > ITEM_LIMITS[kind]) return `${SECTION_NAMES[kind]}: add up to ${ITEM_LIMITS[kind]}.`;
    for (const [i, e] of entries.entries()) {
      const fail = (m) => `${SECTION_NAMES[kind]}, entry ${i + 1}: ${m}`;
      if ((e.start_year || 0) > thisYear || (e.end_year || 0) > thisYear) return fail("the year can't be in the future");
      if (kind === "practice_area" || (kind === "treatment" && e.code)) continue;
      const title = (e.title || "").trim();
      if (kind === "treatment") {
        if (title.length < 3 || title.length > 100) return fail("name the treatment in 3 to 100 characters");
        continue;
      }
      if (title.length < 2) return fail({ award: "name the award", membership: "name the association", experience: "add your role, e.g. Consultant dentist" }[kind]);
      if (kind === "experience") {
        if (!(e.organisation || "").trim()) return fail("add the clinic, hospital or college");
        if (e.start_year == null) return fail("add the year you started");
        if (e.end_year != null && e.end_year < e.start_year) return fail("the end year is before the start year");
      }
    }
    const keys = entries.map((e) => e.code || (e.title || "").trim().toLowerCase());
    if ((kind === "practice_area" || kind === "treatment") && new Set(keys).size !== keys.length) return `${SECTION_NAMES[kind]}: each one can only be added once.`;
    return null;
  }

  /* client/main/src/components/verification/VerificationBanner.tsx describe() */
  function banner(status, c, reqs, canSubmitNow, fmtDate) {
    const NOT_STARTED = {
      tone: "brand", eyebrow: "Action required", title: "Verify yourself as a dentist",
      body: "You signed up as a dentist. Get your registration verified so patients can find and book you, with a “Registration verified” badge on your profile. Four short steps, about 10 minutes.",
      checklist: ["State Dental Council registration certificate", "BDS (and any MDS) degree certificate", "Aadhaar, PAN or passport for a quick selfie check"],
      cta: "Start verification",
    };
    const s = c && c.status;
    if (s === "needs_info") {
      return { tone: "warning", eyebrow: "Action needed", title: "Our verification team needs more information", body: "Update your application with what was asked for and resubmit.", note: c.decision_note, cta: "Update application" };
    }
    if (status === "verified") return null;
    if (s === "submitted" || s === "in_review") {
      const when = c.submitted_at ? fmtDate(c.submitted_at) : null;
      return {
        tone: "info", eyebrow: s === "in_review" ? "Under review" : "Submitted", title: "Your verification is being reviewed",
        body: `${when ? `Submitted on ${when}. ` : ""}Our team checks your registration with your State Dental Council, usually within 2 working days. You'll see the decision here.`,
        cta: "View application",
      };
    }
    if (s === "rejected") {
      return { tone: "danger", eyebrow: "Not approved", title: "We couldn't verify your registration", body: "Review the reason below, correct your details or documents, and submit a new application.", note: c.decision_note, cta: "Start a new application" };
    }
    if (s === "draft") {
      const done = reqs.filter((r) => r.done).length;
      if (done === 0) return NOT_STARTED;
      return {
        tone: "brand", eyebrow: "Verification in progress", title: "Finish verifying your registration",
        body: canSubmitNow ? "Everything's in place. Review your application and submit it to our verification team." : "Your progress is saved. Pick up where you left off.",
        progress: reqs.length ? { done, total: reqs.length } : null,
        checklist: reqs.filter((r) => !r.done).map((r) => r.label).slice(0, 3),
        cta: canSubmitNow ? "Review and submit" : "Continue verification",
      };
    }
    return NOT_STARTED;
  }

  /* server: schemas review.py REJECT_REASONS */
  const REJECT_REASONS = {
    registration_not_found: "We couldn't find this registration on the council's register.",
    registration_mismatch: "The registration details don't match the certificate.",
    registration_lapsed: "This registration has lapsed and hasn't been renewed.",
    documents_not_genuine: "We couldn't accept these documents as genuine.",
    identity_mismatch: "The identity check didn't match the registered dentist.",
    duplicate_account: "This registration is already verified on another FMD account.",
  };

  return {
    COUNTRY_CODE, toPhone, phoneProblem, PASSWORD_RULES, passwordProblem, emailProblem, resolveIdentifier, addressProblem,
    maskEmail, damm, isValidPublicId, newPublicId, normaliseRegNo, cleanCollege, yearProblems, requirements, canSubmit,
    completeness, experience, experienceLine, hubExperienceLine, degreeTitle, drName, fold, searchLanguages,
    SECTION_NAMES, ITEM_LIMITS, itemsProblem, banner, REJECT_REASONS,
  };
})();
if (typeof module !== "undefined") module.exports = P1L;
