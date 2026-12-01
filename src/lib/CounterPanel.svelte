<script lang="ts">
  import { onMount } from "svelte";
  import { invoke } from "@tauri-apps/api/core";

  import {
    DATA_CHANGED_EVENT,
    notifyDataChanged
  } from "$lib/appEvents";

  export let projectId: number;

  type Counter = {
    id: number;
    project_id: number;
    label: string;
    value: number;
    counter_type: string;
    sort_order: number;
    updated_at: string;
  };

  type Pattern = {
    id: number;
    project_id: number;
    display_name: string;
    file_path: string;
    file_type: string;
    current_page: number;
    last_position_note: string;
    last_viewed_at: string;
    metadata_json: string;
  };

  let counters: Counter[] = [];
  let patterns: Pattern[] = [];

  let rowCounter: Counter | null = null;
  let repeatCounter: Counter | null = null;
  let activePattern: Pattern | null = null;

  let positionNote = "";

  let loading = true;
  let savingPosition = false;

  let error = "";
  let positionMessage = "";

  /*
   * ------------------------------------------------------------
   * Load data
   * ------------------------------------------------------------
   */

  async function loadData() {
    error = "";

    try {
      const [loadedCounters, loadedPatterns] = await Promise.all([
        invoke<Counter[]>("list_counters", {
          projectId
        }),

        invoke<Pattern[]>("list_patterns", {
          projectId
        })
      ]);

      counters = loadedCounters;
      patterns = loadedPatterns;

      findStandardCounters();

      activePattern =
        patterns.length > 0
          ? patterns[0]
          : null;

      positionNote =
        activePattern?.last_position_note ?? "";
    } catch (e) {
      console.error("Failed to load counter data:", e);
      error = String(e);
    } finally {
      loading = false;
    }
  }

  /*
   * ------------------------------------------------------------
   * Find Row / Repeat
   * ------------------------------------------------------------
   */

  function findStandardCounters() {
    /*
     * Prefer counter_type because that is the stable identifier.
     * Fall back to the label for older database entries.
     */

    rowCounter =
      counters.find(
        (counter) =>
          counter.counter_type === "row"
      ) ??
      counters.find(
        (counter) =>
          counter.label.toLowerCase() === "row"
      ) ??
      null;

    repeatCounter =
      counters.find(
        (counter) =>
          counter.counter_type === "repeat"
      ) ??
      counters.find(
        (counter) =>
          counter.label.toLowerCase() === "repeat"
      ) ??
      null;
  }

  /*
   * ------------------------------------------------------------
   * Ensure standard counters exist
   * ------------------------------------------------------------
   *
   * This makes older projects compatible with the new UI.
   */

  async function ensureStandardCounters() {
    let changed = false;

    findStandardCounters();

    if (!rowCounter) {
      await invoke<Counter>("create_counter", {
        projectId,
        label: "Row",
        counterType: "row"
      });

      changed = true;
    }

    if (!repeatCounter) {
      await invoke<Counter>("create_counter", {
        projectId,
        label: "Repeat",
        counterType: "repeat"
      });

      changed = true;
    }

    if (changed) {
      counters = await invoke<Counter[]>(
        "list_counters",
        {
          projectId
        }
      );

      findStandardCounters();

      notifyDataChanged();
    }
  }

  /*
   * ------------------------------------------------------------
   * Change counter
   * ------------------------------------------------------------
   */

  async function changeCounter(
    counter: Counter | null,
    delta: number
  ) {
    if (!counter) {
      return;
    }

    error = "";

    try {
      const updated = await invoke<Counter>(
        "increment_counter",
        {
          counterId: counter.id,
          delta
        }
      );

      counters = counters.map((item) =>
        item.id === updated.id
          ? updated
          : item
      );

      findStandardCounters();

      notifyDataChanged();
    } catch (e) {
      console.error("Failed to change counter:", e);
      error = String(e);
    }
  }

  /*
   * ------------------------------------------------------------
   * Reset counters
   * ------------------------------------------------------------
   */

  async function resetCounter(
    counter: Counter | null
  ) {
    if (!counter) {
      return;
    }

    const confirmed = confirm(
      `Reset ${counter.label} to 0?`
    );

    if (!confirmed) {
      return;
    }

    error = "";

    try {
      const updated = await invoke<Counter>(
        "update_counter",
        {
          counterId: counter.id,
          label: counter.label,
          value: 0,
          counterType: counter.counter_type
        }
      );

      counters = counters.map((item) =>
        item.id === updated.id
          ? updated
          : item
      );

      findStandardCounters();

      notifyDataChanged();
    } catch (e) {
      console.error("Failed to reset counter:", e);
      error = String(e);
    }
  }

  /*
   * ------------------------------------------------------------
   * Pattern position
   * ------------------------------------------------------------
   */

  async function savePosition() {
    error = "";
    positionMessage = "";

    if (!activePattern) {
      error = "This project does not have a pattern.";
      return;
    }

    savingPosition = true;

    try {
      /*
       * Preserve the current page value while updating
       * the human-readable position note.
       */
      await invoke("update_pattern_position", {
        patternId: activePattern.id,
        currentPage: activePattern.current_page,
        lastPositionNote: positionNote.trim()
      });

      activePattern = {
        ...activePattern,
        last_position_note: positionNote.trim()
      };

      positionMessage = "Position saved.";

      notifyDataChanged();
    } catch (e) {
      console.error("Failed to save pattern position:", e);
      error = String(e);
    } finally {
      savingPosition = false;
    }
  }

  /*
   * ------------------------------------------------------------
   * Keyboard shortcuts
   * ------------------------------------------------------------
   *
   * Arrow Up / Right = Row +1
   * Arrow Down / Left = Row -1
   *
   * R = Repeat +1
   * Shift + R = Repeat -1
   *
   * Shortcuts are ignored while typing in an input.
   */

  function handleKeydown(event: KeyboardEvent) {
    const target = event.target as HTMLElement;

    if (
      target instanceof HTMLInputElement ||
      target instanceof HTMLTextAreaElement ||
      target instanceof HTMLSelectElement
    ) {
      return;
    }

    if (
      event.key === "ArrowUp" ||
      event.key === "ArrowRight"
    ) {
      event.preventDefault();

      changeCounter(rowCounter, 1);
      return;
    }

    if (
      event.key === "ArrowDown" ||
      event.key === "ArrowLeft"
    ) {
      event.preventDefault();

      changeCounter(rowCounter, -1);
      return;
    }

    if (event.key.toLowerCase() === "r") {
      event.preventDefault();

      changeCounter(
        repeatCounter,
        event.shiftKey ? -1 : 1
      );
    }
  }

  /*
   * ------------------------------------------------------------
   * Lifecycle
   * ------------------------------------------------------------
   */

  onMount(() => {
    async function initialise() {
      loading = true;

      await loadData();

      try {
        await ensureStandardCounters();
      } catch (e) {
        console.error(
          "Failed to initialise standard counters:",
          e
        );

        error = String(e);
      }

      loading = false;
    }

    initialise();

    window.addEventListener(
      DATA_CHANGED_EVENT,
      loadData
    );

    window.addEventListener(
      "keydown",
      handleKeydown
    );

    return () => {
      window.removeEventListener(
        DATA_CHANGED_EVENT,
        loadData
      );

      window.removeEventListener(
        "keydown",
        handleKeydown
      );
    };
  });
</script>

<section class="counter-panel">
  {#if loading}
    <div class="loading">
      Loading counters...
    </div>
  {:else}
    <div class="counters">
      <!-- ROW -->

      <div class="counter-block">
        <div class="counter-title">
          ROW
        </div>

        <div class="counter-value">
          {rowCounter?.value ?? 0}
        </div>

        <div class="counter-controls">
          <button
            type="button"
            class="counter-button minus"
            aria-label="Decrease row"
            on:click={() =>
              changeCounter(rowCounter, -1)}
          >
            −
          </button>

          <button
            type="button"
            class="counter-button plus"
            aria-label="Increase row"
            on:click={() =>
              changeCounter(rowCounter, 1)}
          >
            +
          </button>
        </div>

        <button
          type="button"
          class="reset-button"
          on:click={() =>
            resetCounter(rowCounter)}
        >
          Reset Row
        </button>
      </div>

      <!-- REPEAT -->

      <div class="counter-block">
        <div class="counter-title">
          REPEAT
        </div>

        <div class="counter-value">
          {repeatCounter?.value ?? 0}
        </div>

        <div class="counter-controls">
          <button
            type="button"
            class="counter-button minus"
            aria-label="Decrease repeat"
            on:click={() =>
              changeCounter(repeatCounter, -1)}
          >
            −
          </button>

          <button
            type="button"
            class="counter-button plus"
            aria-label="Increase repeat"
            on:click={() =>
              changeCounter(repeatCounter, 1)}
          >
            +
          </button>
        </div>

        <button
          type="button"
          class="reset-button"
          on:click={() =>
            resetCounter(repeatCounter)}
        >
          Reset Repeat
        </button>
      </div>
    </div>

    <!-- PATTERN POSITION -->

    <div class="position-section">
      <div class="position-heading">
        <span>Pattern Position</span>

        {#if activePattern}
          <small title={activePattern.file_path}>
            {activePattern.display_name}
          </small>
        {/if}
      </div>

      {#if activePattern}
        <div class="position-controls">
          <input
            bind:value={positionNote}
            placeholder="e.g. Sleeve 2, row 14"
            aria-label="Pattern position"
            on:input={() =>
              (positionMessage = "")}
          />

          <button
            type="button"
            class="save-position"
            disabled={savingPosition}
            on:click={savePosition}
          >
            {savingPosition ? "Saving..." : "Save"}
          </button>
        </div>

        {#if positionMessage}
          <div class="saved-message">
            {positionMessage}
          </div>
        {/if}
      {:else}
        <p class="no-pattern">
          No pattern attached to this project.
        </p>
      {/if}
    </div>

    {#if error}
      <div class="error">
        {error}
      </div>
    {/if}
  {/if}
</section>

<style>
  .counter-panel {
    display: flex;
    flex-direction: column;

    width: 100%;
    height: 100%;

    min-width: 0;
    min-height: 0;

    margin: 0;

    gap: 0.55rem;
  }

  /*
   * =========================================
   * Two Counters
   * =========================================
   */

  .counters {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr);

    width: 100%;
    min-width: 0;

    gap: 0.55rem;
  }

  .counter-block {
    display: flex;
    flex-direction: column;
    align-items: center;

    min-width: 0;

    padding: 0.55rem;

    border: 1px solid var(--border);
    border-radius: 12px;

    background: var(--panel-light);

    text-align: center;
  }

  .counter-title {
    color: var(--text-muted);

    font-size: 0.75rem;
    font-weight: 700;

    letter-spacing: 0.12em;

    text-transform: uppercase;
  }

  .counter-value {
    margin: 0.15rem 0 0.35rem;

    color: white;

    font-size: 3.2rem;
    font-weight: 800;
    line-height: 1;
  }

  /*
   * =========================================
   * Counter Buttons
   * =========================================
   */

  .counter-controls {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr);

    width: 100%;

    gap: 0.4rem;
  }

  .counter-button {
    width: 100%;
    height: 58px;

    margin: 0;
    padding: 0;

    border-radius: 12px;

    font-size: 2rem;
    font-weight: 800;

    line-height: 1;
  }

  .counter-button.plus {
    background:
      linear-gradient(
        135deg,
        #ffcb7b,
        #ffb14d
      );

    color: #2e2b37;
  }

  .counter-button.minus {
    background: rgba(
      255,
      255,
      255,
      0.08
    );
  }

  .reset-button {
    width: 100%;

    margin: 0.35rem 0 0;
    padding: 0.3rem;

    background: transparent;

    color: var(--text-muted);

    border: 1px solid
      rgba(255, 255, 255, 0.08);

    border-radius: 7px;

    font-size: 0.7rem;
    font-weight: 600;
  }

  /*
   * =========================================
   * Pattern Position
   * =========================================
   */

  .position-section {
    width: 100%;
    min-width: 0;

    padding: 0.55rem;

    border: 1px solid var(--border);
    border-radius: 11px;

    background: var(--panel);
  }

  .position-heading {
    display: flex;
    align-items: center;
    justify-content: space-between;

    min-width: 0;

    margin-bottom: 0.35rem;

    gap: 0.5rem;
  }

  .position-heading > span {
    flex-shrink: 0;

    color: white;

    font-size: 0.85rem;
    font-weight: 700;
  }

  .position-heading small {
    min-width: 0;

    overflow: hidden;

    color: var(--text-muted);

    font-size: 0.7rem;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .position-controls {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      auto;

    min-width: 0;

    gap: 0.4rem;
  }

  .position-controls input {
    min-width: 0;

    margin: 0;
    padding: 0.55rem;

    border-radius: 8px;

    font-size: 0.85rem;
  }

  .save-position {
    margin: 0;
    padding: 0.5rem 0.75rem;

    border-radius: 8px;

    font-size: 0.8rem;
  }

  .saved-message {
    margin-top: 0.3rem;

    color: var(--success);

    font-size: 0.72rem;
  }

  .no-pattern {
    margin: 0;

    color: var(--text-muted);

    font-size: 0.8rem;
  }

  /*
   * =========================================
   * Status
   * =========================================
   */

  .loading {
    display: flex;
    align-items: center;
    justify-content: center;

    flex: 1;

    color: var(--text-muted);

    font-size: 0.9rem;
  }

  .error {
    padding: 0.4rem 0.55rem;

    border: 1px solid
      rgba(255, 141, 141, 0.3);

    border-radius: 8px;

    background:
      rgba(255, 141, 141, 0.1);

    color: var(--danger);

    font-size: 0.75rem;
  }

  button:disabled {
    cursor: default;
    opacity: 0.55;
  }

  /*
   * =========================================
   * Narrow Mobile Fallback
   * =========================================
   */

  @media (max-width: 650px) {
    .counters {
      grid-template-columns: 1fr;
    }

    .counter-value {
      font-size: 3rem;
    }
  }
</style>