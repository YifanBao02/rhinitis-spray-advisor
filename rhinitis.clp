;;; Initial OTC Nasal Spray Selection
;;; Native CLIPS 6.x: (load "rhinitis.clp") (reset) (run)
;;; Synthetic demo: (demo) (run)
;;; Scope: US adults with diagnosed nasal allergies, current symptoms,
;;; and no current nasal allergy medicine. No dosing, combinations or switching.
;;; FP = Flonase Allergy Relief; AZ = Astepro Allergy.
;;;
;;; Knowledge sources (reviewed 2026-12-09):
;;; L1: Flonase Allergy Relief, Drug Facts, updated 2024-12-19.
;;; https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=b6134ba0-b70a-4eac-9a82-cef64b242c1d
;;; L2: Astepro Allergy, Drug Facts, updated 2026-11-16.
;;; https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=e0640846-19a6-7f79-e053-2995a90a8176
;;; G1: ARIA-EAACI 2024-2025, Part I, sections 5.2.1 and 5.3.2.
;;; https://doi.org/10.1111/all.70131
;;; P: Project policy for adult scope, review pauses, unknown answers and ranking.
;;; A candidate has passed only the implemented checks; it is not a prescription.

;;; 1. Data model: case answers, label knowledge, derived findings and results.
; Set TRUE after reset to include internal diagnostics in the output.
(defglobal ?*debug-output* = FALSE)
(deftemplate session (slot phase (default collect)))
(deftemplate mode (slot value (allowed-symbols interactive batch)))
(deftemplate answer (slot key) (slot value))
(deftemplate required (slot key))
(deftemplate check
  (slot key) (slot trigger) (slot effect) (slot drug (default both))
  (slot source) (slot reason (type STRING)))
(deftemplate finding
  (slot rule-id) (slot effect) (slot drug (default both))
  (slot source) (slot reason (type STRING)))
(deftemplate candidate (slot drug (allowed-symbols fp az)))
(deftemplate result
  (slot code) (slot primary (default none))
  (multislot options) (slot message (type STRING)))

(deffacts initial
  (session) (mode (value interactive))
  ; Exclusion affects a product; review pauses the entire comparison (P).
  (check (key pregnant) (trigger yes) (effect review) (source L1-L2)
    (reason "Because you are pregnant or breastfeeding, ask a healthcare professional before using either spray."))
  (check (key allergy) (trigger fp) (effect exclude) (drug fp) (source L1)
    (reason "Do not use Flonase because you reported an allergy to it or one of its ingredients."))
  (check (key allergy) (trigger az) (effect exclude) (drug az) (source L2)
    (reason "Do not use Astepro because you reported an allergy to it or one of its ingredients."))
  (check (key allergy) (trigger both) (effect exclude) (source L1-L2)
    (reason "You reported allergies to both sprays or their ingredients. Do not use either product."))
  (check (key nose) (trigger unhealed) (effect exclude) (drug fp) (source L1)
    (reason "Do not use Flonase while a nose injury or nasal surgery has not healed."))
  (check (key nose) (trigger unhealed) (effect review) (drug az) (source L2)
    (reason "Ask a doctor before using Astepro if a nose injury or nasal surgery has not healed."))
  (check (key nose) (trigger recent) (effect review) (drug az) (source L2)
    (reason "Ask a doctor before using Astepro if you have recently had sores inside your nose or nasal surgery."))
  (check (key nose) (trigger both) (effect exclude) (drug fp) (source L1)
    (reason "Do not use Flonase while a nose injury or nasal surgery has not healed."))
  (check (key nose) (trigger both) (effect review) (drug az) (source L2)
    (reason "Your recent nose problems should be checked by a doctor before you use Astepro."))
  (check (key eyes) (trigger yes) (effect review) (drug fp) (source L1)
    (reason "Ask a doctor before using Flonase because you reported glaucoma or cataracts."))
  (check (key interacting-meds) (trigger yes) (effect review) (drug fp) (source L1)
    (reason "Ask a doctor or pharmacist whether Flonase can be used with the other medicine you reported."))
  (check (key sedative) (trigger yes) (effect review) (drug az) (source L2-P)
    (reason "The other medicine you reported may increase sleepiness with Astepro. Ask a pharmacist before choosing a spray.")))

;;; 2. Interview helpers. Selection decisions are implemented in defrule constructs.
(deffunction value-of (?key)
  (do-for-all-facts ((?a answer)) (eq ?a:key ?key) (return ?a:value))
  (return unknown))

(deffunction question-topic (?key)
  (switch ?key
    (case age then (return "your age"))
    (case diagnosed then (return "whether a healthcare professional has diagnosed nasal allergies"))
    (case current then (return "whether you are already using allergy medicine"))
    (case symptoms then (return "whether you have nasal symptoms now"))
    (case pregnant then (return "whether you are pregnant or breastfeeding"))
    (case allergy then (return "any past allergic reaction to these sprays or their ingredients"))
    (case nose then (return "recent sores, injury or surgery involving your nose"))
    (case eyes then (return "any history of glaucoma or cataracts"))
    (case interacting-meds then (return "the other medicines you take"))
    (case sedative then (return "whether you take medicine that may make you sleepy"))
    (default (return "an unanswered question"))))

(deffunction ask (?key ?text $?allowed)
  (printout t crlf ?text crlf "Please enter: " (implode$ ?allowed) crlf "> ")
  (bind ?v (read))
  (while (not (member$ ?v ?allowed)) do
    (printout t "Please choose one of the answers shown: ") (bind ?v (read)))
  (assert (answer (key ?key) (value ?v))) (return ?v))
(deffunction ask-age ()
  (printout t crlf "Q1. How old are you? Enter your age in years, or unknown if you are not sure." crlf "> ")
  (bind ?v (read))
  (while (not (or (eq ?v unknown) (and (integerp ?v) (>= ?v 0)))) do
    (printout t "Please enter your age as a whole number, or unknown if you are not sure: ") (bind ?v (read)))
  (assert (answer (key age) (value ?v))))
(deffunction initial-interview ()
  (printout t crlf "CHOOSING AN ALLERGY NASAL SPRAY" crlf
    "For adults with diagnosed nasal allergies who are not currently using allergy medicine." crlf
    "This class project helps compare two sprays. It does not replace advice from a healthcare professional." crlf
    "Type one of the answers shown. Type unknown if you are not sure." crlf)
  (ask-age)
  (if (or (eq (value-of age) unknown) (< (value-of age) 18)) then (return))
  (ask diagnosed "Q2. Has a healthcare professional told you that you have nasal allergies, also called allergic rhinitis or hay fever?" yes no unknown)
  (if (neq (value-of diagnosed) yes) then (return))
  (ask current "Q3. Are you currently using any medicine for nasal allergies, including tablets or nasal sprays?" yes no unknown)
  (if (neq (value-of current) no) then (return))
  ; Individual nasal symptoms do not distinguish the products in this model.
  (ask symptoms "Q4. Are a blocked nose, runny nose, sneezing or an itchy nose bothering you now?" yes no unknown)
  (if (neq (value-of symptoms) yes) then (return))
  (ask pregnant "Q5. Are you pregnant or breastfeeding?" yes no unknown)
  (if (neq (value-of pregnant) no) then (return))
  (ask allergy "Q6. Have you ever had an allergic reaction to Flonase Allergy Relief, Astepro Allergy, or any of their ingredients? Enter fp for Flonase, az for Astepro, both, neither, or unknown." fp az both neither unknown)
  (if (or (eq (value-of allergy) both) (eq (value-of allergy) unknown)) then (return))
  (ask nose "Q7. Any nose problems? Enter unhealed for an injury or surgery that has not healed; recent for recent sores inside your nose or nasal surgery; both; neither; or unknown." unhealed recent both neither unknown)
  (ask eyes "Q8. Do you have, or have you ever had, glaucoma or cataracts?" yes no unknown)
  (ask interacting-meds "Q9. Are you taking HIV medicine, a steroid medicine (inhaler, cream, tablet or spray), or ketoconazole tablets?" yes no unknown)
  (ask sedative "Q10. Do you take sleeping medicines, sedatives, tranquilizers or other medicines that may make you sleepy?" yes no unknown))

(defrule collect-initial
  (mode (value interactive)) ?s <- (session (phase collect))
  => (initial-interview) (modify ?s (phase screening)))

;;; 3. Require only answers on the active path; unknown is not a negative answer.
(defrule require-age
  (session (phase screening)) => (assert (required (key age))))
(defrule require-diagnosis
  (session (phase screening)) (answer (key age) (value ?n&:(integerp ?n)))
  (test (>= ?n 18)) => (assert (required (key diagnosed))))
(defrule require-current
  (session (phase screening)) (required (key diagnosed)) (answer (key diagnosed) (value yes))
  => (assert (required (key current))))
(defrule require-symptoms
  (session (phase screening)) (required (key current)) (answer (key current) (value no))
  => (assert (required (key symptoms))))
(defrule require-pregnancy
  (session (phase screening)) (required (key symptoms)) (answer (key symptoms) (value yes))
  => (assert (required (key pregnant))))
(defrule require-allergy
  (session (phase screening)) (required (key pregnant)) (answer (key pregnant) (value no))
  => (assert (required (key allergy))))
(defrule require-label-screen
  (session (phase screening)) (required (key allergy)) (answer (key pregnant) (value no))
  (answer (key allergy) (value fp|az|neither))
  => (foreach ?key (create$ nose eyes interacting-meds sedative)
    (assert (required (key ?key)))))
(defrule identify-unknown
  (session (phase screening)) (required (key ?k))
  (test (eq (value-of ?k) unknown))
  => (assert (finding (rule-id ?k) (effect pending) (source P)
    (reason (str-cat "Please check " (question-topic ?k) ".")))))

;;; 4. Match label knowledge to required answers and record the resulting findings.
(defrule apply-label-check
  (session (phase screening)) (required (key ?k))
  (check (key ?k) (trigger ?v) (effect ?e) (drug ?d) (source ?src) (reason ?why))
  (answer (key ?k) (value ?v))
  => (assert (finding (rule-id ?k) (effect ?e) (drug ?d) (source ?src) (reason ?why))))

; Rule priorities control workflow, not clinical urgency.
(defrule outside-age
  (declare (salience -10)) (session (phase screening)) (not (result))
  (answer (key age) (value ?n&:(integerp ?n))) (test (< ?n 18))
  => (assert (result (code outside-scope) (message "This tool is for adults aged 18 and older. Ask a pharmacist about options for your age."))))
(defrule outside-diagnosis
  (declare (salience -11)) (session (phase screening)) (not (result))
  (required (key diagnosed)) (answer (key diagnosed) (value no))
  => (assert (result (code outside-scope) (message "This tool is for people already diagnosed with nasal allergies. Ask a healthcare professional about your symptoms first."))))
(defrule current-treatment-outside
  (declare (salience -12)) (session (phase screening)) (not (result))
  (required (key current)) (answer (key current) (value yes))
  => (assert (result (code current-treatment-review)
    (message "You are already using allergy medicine. This tool is for initial selection only. Ask a pharmacist before adding or changing medicines."))))
(defrule no-current-symptoms
  (declare (salience -13)) (session (phase screening)) (not (result))
  (required (key symptoms)) (answer (key current) (value no)) (answer (key symptoms) (value no))
  => (assert (result (code no-new-medicine) (message "You have not reported any nasal symptoms right now. This tool does not suggest starting a new medicine."))))
(defrule review-before-selection
  (declare (salience -20)) (session (phase screening)) (not (result))
  (finding (effect review))
  => (assert (result (code consult)
    (message "Ask a doctor or pharmacist before choosing a spray. See the reasons below."))))
(defrule both-products-allergy
  (declare (salience -21)) (session (phase screening)) (not (result))
  (finding (effect exclude) (drug both))
  => (assert (result (code no-option) (message "Do not use either spray because of the allergies you reported. Ask a pharmacist about other options."))))
(defrule clarify-screening
  (declare (salience -30)) (session (phase screening)) (not (result))
  (finding (effect pending))
  => (assert (result (code clarify) (message "We need a little more information before suggesting a spray. See the unanswered items below."))))

; Candidate eligibility requires complete, explicitly acceptable screening answers.
; Absence of a finding alone does not establish eligibility.
(defrule eligible-fp
  (declare (salience -40)) (session (phase screening)) (not (result))
  (answer (key age) (value ?n&:(integerp ?n))) (test (>= ?n 18))
  (answer (key diagnosed) (value yes)) (answer (key current) (value no))
  (answer (key symptoms) (value yes)) (answer (key pregnant) (value no))
  (answer (key allergy) (value az|neither)) (answer (key nose) (value neither))
  (answer (key eyes) (value no)) (answer (key interacting-meds) (value no))
  (answer (key sedative) (value no))
  (not (finding (effect review|pending)))
  => (assert (candidate (drug fp))))
(defrule eligible-az
  (declare (salience -40)) (session (phase screening)) (not (result))
  (answer (key age) (value ?n&:(integerp ?n))) (test (>= ?n 18))
  (answer (key diagnosed) (value yes)) (answer (key current) (value no))
  (answer (key symptoms) (value yes)) (answer (key pregnant) (value no))
  (answer (key allergy) (value fp|neither)) (answer (key nose) (value neither))
  (answer (key eyes) (value no)) (answer (key interacting-meds) (value no))
  (answer (key sedative) (value no))
  (not (finding (effect review|pending)))
  => (assert (candidate (drug az))))
(defrule enter-preferences
  (declare (salience -50)) ?s <- (session (phase screening))
  (not (result)) (candidate)
  => (modify ?s (phase preferences)))

;;; 5. Ask preference questions only when the relevant candidates remain.

(defrule ask-steroid
  (declare (salience 50)) (session (phase preferences)) (mode (value interactive))
  (candidate (drug fp)) (not (answer (key steroid)))
  => (ask steroid "Q11. Would you consider a steroid nasal spray such as Flonase? It reduces inflammation inside the nose." yes no unknown))
(defrule decline-fp
  (declare (salience 40)) (session (phase preferences))
  ?c <- (candidate (drug fp)) (answer (key steroid) (value no))
  => (retract ?c) (assert (finding (rule-id Q11) (effect preference-exclusion)
    (drug fp) (source G1-P) (reason "Flonase contains a steroid, which you said you would prefer not to use."))))
(defrule missing-steroid-batch
  (declare (salience 15)) (session (phase preferences)) (candidate (drug fp))
  (not (answer (key steroid))) (not (result))
  => (assert (result (code clarify) (message "Please tell us whether you would consider a steroid spray. You can answer unknown if you are not sure."))))
(defrule ask-priorities
  (declare (salience 10)) (session (phase preferences)) (mode (value interactive))
  (not (result)) (candidate (drug fp)) (candidate (drug az))
  (answer (key steroid))
  (not (answer (key priority)))
  => (ask priority "Q12. What matters most to you? Enter fast for faster relief, drowsiness for avoiding sleepiness, both, neither, or unknown." fast drowsiness both neither unknown))

;;; 6. Compare remaining options without forcing a ranking for uncertain priorities.
(defrule two-options
  (declare (salience 0)) (session (phase preferences)) (not (result))
  (candidate (drug fp)) (candidate (drug az))
  (answer (key steroid) (value yes|unknown))
  (answer (key priority) (value ?p))
  =>
  (bind ?primary none)
  (bind ?msg "You could consider either spray. Astepro may give faster relief, while Flonase may suit a preference to avoid sleepiness.")
  (if (eq ?p fast) then (bind ?primary az)
    (bind ?msg "Astepro may suit your preference for faster relief. Flonase is another option."))
  (if (eq ?p drowsiness) then (bind ?primary fp)
    (bind ?msg "Flonase may suit your preference to avoid sleepiness. Astepro is another option, but it may make you sleepy."))
  (if (and (eq ?p neither) (eq (value-of steroid) yes)) then (bind ?primary fp)
    (bind ?msg "You could consider either spray. Guidelines generally favor a nasal steroid such as Flonase, but the choice depends on your needs and preferences."))
  (assert (result (code compare) (primary ?primary) (options fp az) (message ?msg))))
(defrule one-fp
  (session (phase preferences)) (not (result))
  (candidate (drug fp)) (not (candidate (drug az)))
  (answer (key steroid) (value yes|unknown))
  => (assert (result (code option) (options fp)
    (message "Of the two sprays compared here, Flonase is the option that fits your answers. See the reasons below."))))
(defrule one-az
  (session (phase preferences)) (not (result))
  (candidate (drug az)) (not (candidate (drug fp)))
  => (assert (result (code option) (options az)
    (message "Of the two sprays compared here, Astepro is the option that fits your answers. See the reasons below."))))
(defrule no-option-preferences
  (session (phase preferences)) (not (result)) (not (candidate))
  => (assert (result (code no-option) (message "Neither spray fits the preferences and precautions you reported. Ask a pharmacist about other options."))))
(defrule missing-priority-batch
  (declare (salience -10)) (session (phase preferences)) (not (result))
  (candidate (drug fp)) (candidate (drug az)) (not (answer (key priority)))
  => (assert (result (code clarify) (message "Please tell us what matters most to you: faster relief, avoiding sleepiness, both, or neither. You can also answer unknown."))))

;;; 7. Patient advice, with optional internal diagnostics.
(defrule report-result
  (declare (salience -100)) ?s <- (session (phase ?p&~done))
  (result (code ?code) (primary ?primary) (options $?options) (message ?msg))
  =>
  (printout t crlf "========== YOUR RESULT ==========" crlf)
  ; Consultation findings already contain the reason and next step.
  (if (neq ?code consult) then (printout t ?msg crlf))
  (if (> (length$ ?options) 0) then
    (printout t crlf "You could consider:" crlf)
    (if (member$ fp ?options) then (printout t "- Flonase Allergy Relief" crlf))
    (if (member$ az ?options) then (printout t "- Astepro Allergy" crlf)))
  (if (any-factp ((?f finding)) TRUE) then
    (if (neq ?code consult) then (printout t crlf "Reasons:" crlf))
    (do-for-all-facts ((?f finding)) TRUE (printout t "- " ?f:reason crlf)))
  (if (member$ fp ?options) then
    (printout t crlf "Before using Flonase:" crlf
      "- Read and follow the package instructions. If symptoms do not improve within 7 days, stop and ask a doctor." crlf
      "- Stop and ask a doctor for new vision changes, a constant whistling sound in your nose," crlf
      "  severe or frequent nosebleeds, or new severe facial pain or thick nasal discharge." crlf
      "- If you have an allergic reaction to this product, stop using it and seek medical help right away." crlf
      "- Stop and ask a doctor if you have, or come into contact with someone who has, chickenpox, measles or tuberculosis." crlf
      "- After 6 months of daily use, ask a doctor whether you can continue." crlf
      "Full package information:" crlf
      "https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=b6134ba0-b70a-4eac-9a82-cef64b242c1d" crlf))
  (if (member$ az ?options) then
    (printout t crlf "Before using Astepro:" crlf
      "- It may make you sleepy. Avoid alcohol and be careful when driving or using machinery." crlf
      "- Sedatives and tranquilizers may increase sleepiness." crlf
      "- Stop and ask a doctor if you have an allergic reaction or severe or frequent nosebleeds." crlf
      "- Read and follow all package instructions." crlf
      "Full package information:" crlf
      "https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=e0640846-19a6-7f79-e053-2995a90a8176" crlf))

  (if (> (length$ ?options) 0) then
    (printout t crlf "These suggestions use only the answers you provided; they do not guarantee a medicine is safe for you." crlf
      "This class project has not been tested in patient care. Read the label and ask a pharmacist if you are unsure." crlf))

  (if ?*debug-output* then
  (printout t crlf "========== INTERNAL TEST INFORMATION ==========" crlf
    "For project testing only - not additional treatment advice." crlf
    "Decision: " ?code crlf "Options: ")
  (if (> (length$ ?options) 0) then
    (printout t (implode$ ?options) crlf)
   else (printout t "none" crlf))
  (printout t "Primary discussion option: " ?primary crlf)
  (if (any-factp ((?f finding)) TRUE) then
    (printout t "Recorded rule findings:" crlf)
    (do-for-all-facts ((?f finding)) TRUE
      (printout t "- [" ?f:rule-id "; " ?f:source "; " ?f:effect "] " ?f:reason crlf))
   else (printout t "Recorded rule findings: none" crlf))
  (printout t "Codes: fp = Flonase Allergy Relief; az = Astepro Allergy." crlf
    "Sources: L1 = Flonase label; L2 = Astepro label; G1 = ARIA-EAACI; P = project policy." crlf
    "Project policy may pause selection for professional review; this is not a claim that both drugs are contraindicated." crlf
    "Full sources and rule comments: rhinitis.clp." crlf))
  (modify ?s (phase done)))

; Synthetic example: age 28, accepts a steroid, prioritizes avoiding sleepiness.
(deffunction demo ()
  (reset)
  (do-for-all-facts ((?m mode)) TRUE (retract ?m))
  (assert (mode (value batch)))
  (do-for-all-facts ((?s session)) TRUE (modify ?s (phase screening)))
  (assert (answer (key age) (value 28)) (answer (key diagnosed) (value yes))
    (answer (key current) (value no)) (answer (key symptoms) (value yes))
    (answer (key allergy) (value neither)) (answer (key nose) (value neither))
    (answer (key steroid) (value yes)) (answer (key priority) (value drowsiness)))
  (foreach ?key (create$ pregnant eyes interacting-meds sedative)
    (assert (answer (key ?key) (value no)))))
