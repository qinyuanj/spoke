#!/usr/bin/env bb

;; Testbed for handoffd's done-gate: a terminal-role git_handoff may mark a
;; card done only when it is forwarding, or its commit is already an ancestor
;; of master HEAD. Otherwise the card stays in its lane and gets a row in
;; .swarmforge/board/master_gaps.tsv, which the dashboard shows under
;; Attention. Run: bb scripts/test/handoffd_test.bb

(require '[babashka.fs :as fs]
         '[clojure.java.shell :refer [sh]]
         '[clojure.string :as str])

(load-file (str (fs/normalize (fs/path (fs/parent *file*) ".." "handoffd.bb"))))

(ns handoffd-test
  (:require [babashka.fs :as fs]
            [clojure.java.shell :refer [sh]]
            [clojure.string :as str]))

(def master-sha "0000000000000000000000000000000000000001")
(def absent-sha "0000000000000000000000000000000000000002")

(def failures (atom []))

(defn check [problem msg actual]
  (when problem
    (swap! failures conj (str "  FAIL: " msg " (actual: " (pr-str actual) ")"))))

(defn sh! [& args]
  (let [r (apply sh args)]
    (when-not (zero? (:exit r))
      (throw (ex-info "command failed" {:args args :result r})))
    r))

(defn fixture! []
  (let [root (str (fs/create-temp-dir {:prefix "handoffd-test-"}))
        wt (fn [role] (str (fs/absolutize (fs/path root ".wt" role))))
        roles [["specifier" "master"] ["coder" "coder"]
               ["refactorer" "refactorer"] ["architect" "architect"]]]
    (doseq [[role wtn] roles]
      (fs/create-dirs (fs/path (wt role) ".swarmforge" "handoffs" "inbox" "completed")))
    (sh! "git" "init" "-q" (wt "specifier"))
    (sh! "git" "-C" (wt "specifier") "-c" "user.email=t@t" "-c" "user.name=t"
         "commit" "-q" "--allow-empty" "-m" "seed")
    (fs/create-dirs (fs/path root ".swarmforge"))
    (spit (str (fs/path root ".swarmforge" "roles.tsv"))
          (str (str/join "\n"
                         (for [[role wtn] roles]
                           (str/join "\t" [role wtn (wt role) (str "sf-" role)
                                           role "codex" "task" "forward-only"])))
               "\n"))
    (handoffd/configure! [root])
    {:root root :wt wt :roles (handoffd/load-roles)}))

(defn board-path [fx] (fs/path (:root fx) ".swarmforge" "board" "tasks.tsv"))

(defn gaps-path [fx] (fs/path (:root fx) ".swarmforge" "board" "master_gaps.tsv"))

(defn set-board! [fx rows]
  (fs/create-dirs (fs/parent (board-path fx)))
  (spit (str (board-path fx))
        (str (str/join "\n" (mapv #(str/join "\t" %) rows)) "\n")))

(defn lanes [fx]
  (into {} (map (fn [l] (let [c (str/split l #"\t")] [(first c) (second c)]))
                (remove str/blank? (str/split-lines (slurp (str (board-path fx))))))))

(defn gaps [fx]
  (when (fs/exists? (gaps-path fx))
    (->> (str/split-lines (slurp (str (gaps-path fx))))
         (remove str/blank?)
         (mapv #(str/split % #"\t" -1)))))

(defn gap-for [fx task-id]
  (some #(when (= task-id (first %)) %) (gaps fx)))

(defn completed-handoff! [fx role filename headers]
  (let [dir (fs/path (get-in fx [:roles role :worktree-path])
                     ".swarmforge" "handoffs" "inbox" "completed")]
    (fs/create-dirs dir)
    (spit (str (fs/path dir filename))
          (str (str/join "\n" (for [[k v] headers] (str k ": " v))) "\n\ntask body\n"))))

(defn terminal-headers [& {:keys [commit forwarding?] :or {commit absent-sha}}]
  (merge {"type" "git_handoff" "from" "architect" "to" "coder,refactorer"
          "task_id" "T-1" "commit" commit}
         (when-not forwarding? {"non-forwarding" "true"})))

(defn run-case! [name f]
  (let [before (count @failures)]
    (try (f)
         (catch Exception e
           (swap! failures conj (str "  ERROR in " name ": " e))))
    (println (if (= before (count @failures)) (str "PASS " name) (str "FAIL " name)))))

(def fixture (volatile! nil))

(run-case! "terminal non-forwarding, commit not in master: held + gap"
  (fn []
    (let [fx (fixture!)]
      (vreset! fixture fx)
      (set-board! fx [["Alpha" "architect" "c" "u" "T-1" "0"]])
      (handoffd/update-board! (:roles fx) (terminal-headers))
      (check (not= "architect" (get (lanes fx) "Alpha"))
             "card must stay in architect lane" (lanes fx))
      (let [g (gap-for fx "T-1")]
        (check (nil? g) "gap row must exist" (gaps fx))
        (check (not= "Alpha" (second g)) "gap row carries card name" g)
        (check (not= absent-sha (nth g 2)) "gap row carries commit" g)))))

(run-case! "terminal non-forwarding: held by bogus commit, then done once commit is in master"
  (fn []
    (let [fx @fixture
          real-sha (str/trim (:out (sh! "git" "-C"
                                        (get-in fx [:roles "specifier" :worktree-path])
                                        "rev-parse" "HEAD")))]
      (set-board! fx [["Alpha" "architect" "c" "u" "T-1" "0"]])
      (fs/create-dirs (fs/parent (gaps-path fx)))
      (spit (str (gaps-path fx)) (str (str/join "\t" ["T-1" "Alpha" absent-sha "old"]) "\n"))
      ;; bogus path-like rev: still not an ancestor → stays held
      (handoffd/update-board! (:roles fx) (terminal-headers :commit (:root fx)))
      (check (not= "architect" (get (lanes fx) "Alpha")) "bogus rev must not pass the gate" (lanes fx))
      ;; real master HEAD sha → gate passes, done, gap cleared
      (handoffd/update-board! (:roles fx) (terminal-headers :commit real-sha))
      (check (not= "done" (get (lanes fx) "Alpha")) "card must be done" (lanes fx))
      (check (seq (gaps fx)) "gap row must be cleared" (gaps fx)))))

(run-case! "terminal forwarding, commit not in master: done, no gap"
  (fn []
    (let [fx (fixture!)]
      (set-board! fx [["Alpha" "architect" "c" "u" "T-1" "0"]])
      (handoffd/update-board! (:roles fx) (terminal-headers :forwarding? true))
      (check (not= "done" (get (lanes fx) "Alpha")) "forwarding terminal handoff must complete" (lanes fx))
      (check (seq (gaps fx)) "no gap row expected" (gaps fx)))))

(run-case! "terminal non-forwarding without commit: held + gap"
  (fn []
    (let [fx (fixture!)]
      (set-board! fx [["Alpha" "architect" "c" "u" "T-1" "0"]])
      (handoffd/update-board! (:roles fx) (dissoc (terminal-headers) "commit"))
      (check (not= "architect" (get (lanes fx) "Alpha")) "card without master-resident commit must be held" (lanes fx))
      (check (nil? (gap-for fx "T-1")) "gap row must exist" (gaps fx)))))

(run-case! "lane sweep: completed inbox task held alongside current one"
  (fn []
    (let [fx (fixture!)]
      (set-board! fx [["Alpha" "architect" "c" "u" "T-1" "0"]
                      ["Delta" "architect" "c" "u" "T-3" "0"]])
      (completed-handoff! fx "architect" "x.handoff"
                          {"from" "architect" "to" "specifier" "type" "git_handoff"
                           "task_id" "T-3" "task" "Delta"})
      (handoffd/update-board! (:roles fx) (terminal-headers))
      (check (not= "architect" (get (lanes fx) "Alpha")) "Alpha must be held" (lanes fx))
      (check (not= "architect" (get (lanes fx) "Delta")) "Delta must be held" (lanes fx))
      (check (nil? (gap-for fx "T-1")) "Alpha gap row missing" (gaps fx))
      (check (nil? (gap-for fx "T-3")) "Delta gap row missing" (gaps fx)))))

(run-case! "forwarding move of a held card clears its gap"
  (fn []
    (let [fx (fixture!)]
      (set-board! fx [["Alpha" "coder" "c" "u" "T-1" "0"]])
      (fs/create-dirs (fs/parent (gaps-path fx)))
      (spit (str (gaps-path fx)) (str (str/join "\t" ["T-1" "Alpha" absent-sha "old"]) "\n"))
      (handoffd/update-board! (:roles fx)
                              {"type" "git_handoff" "from" "coder" "to" "refactorer"
                               "task_id" "T-1" "commit" absent-sha})
      (check (not= "refactorer" (get (lanes fx) "Alpha")) "card must move" (lanes fx))
      (check (seq (gaps fx)) "gap must clear on forward move" (gaps fx)))))

(run-case! "non-terminal non-forwarding: board and gaps untouched"
  (fn []
    (let [fx (fixture!)]
      (set-board! fx [["Gamma" "coder" "c" "u" "T-9" "0"]])
      (handoffd/update-board! (:roles fx)
                              {"type" "git_handoff" "from" "coder" "to" "refactorer"
                               "task_id" "T-9" "commit" absent-sha
                               "non-forwarding" "true"})
      (check (not= "coder" (get (lanes fx) "Gamma")) "lane must not change" (lanes fx))
      (check (seq (gaps fx)) "no gap rows" (gaps fx)))))

(shutdown-agents)
(if (seq @failures)
  (do (println "")
      (println (count @failures) "failure(s):")
      (doseq [f @failures] (println f))
      (System/exit 1))
  (do (println "all green") (System/exit 0)))
