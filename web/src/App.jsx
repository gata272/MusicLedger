import React, { useEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { TabBar, SegmentedControl, Switch, Input, Button } from "glisse";
import { MARKUP } from "./markup.js";
import { initLegacy } from "./legacy.js";

// 浮遊する操作部品（タブバー・期間切替・検索・表示切替・スイッチ・主ボタン）は
// Glisse の実屈折ガラスで構成する。本文と一覧は静かな面のまま。
// ロジックは現行版をそのままモジュール化した legacy.js が担い、
// Glisse 部品は既存の（隠した）コントロールへ操作を中継する。

const TABS = [
  { value: "stats", label: "統計", icon: <Icon d="M4 20V10M10 20V4M16 20v-7M22 20H2" /> },
  { value: "arch", label: "考古学", icon: <Icon d="M12 21a9 9 0 1 1 9-9M12 7v5l3 3" /> },
  { value: "disco", label: "制覇率", icon: <Icon d="M12 21a9 9 0 1 0-9-9M12 12l6-6" /> },
  { value: "data", label: "データ", icon: <Icon d="M12 3v12m0 0 4-4m-4 4-4-4M4 17v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2" /> }
];

function Icon({ d }) {
  return (
    <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor"
      strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d={d} />
    </svg>
  );
}

function clickLegacy(selector) {
  const el = document.querySelector(selector);
  if (el) el.click();
}

export default function App() {
  const [tab, setTab] = useState("stats");
  const [period, setPeriod] = useState("all");
  const [discoSeg, setDiscoSeg] = useState("unheard");
  const [merge, setMerge] = useState(true);
  const [search, setSearch] = useState("");
  const [fetching, setFetching] = useState(false);
  const [mounts, setMounts] = useState({});
  const startedRef = useRef(false);

  useEffect(() => {
    if (startedRef.current) return;
    startedRef.current = true;
    window.__mlOnTab = (name) => setTab(name);
    initLegacy();
    const ids = ["glisse-period", "glisse-search", "glisse-disco-seg", "glisse-merge",
      "glisse-disco-fetchBtn", "glisse-pickBtn", "glisse-cardBtn"];
    const found = {};
    for (const id of ids) found[id] = document.getElementById(id);
    setMounts(found);
    const mergeEl = document.getElementById("disco-mergeToggle");
    if (mergeEl) setMerge(mergeEl.checked);
    // 旧ロジック側で状態が変わる場合（カスタム期間・年別で期間選択が外れる、
    // カタログ取得中はボタンが無効になる）もGlisse部品の表示に反映する。
    const periodSeg = document.getElementById("periodSeg");
    if (periodSeg) {
      new MutationObserver(() => {
        const on = periodSeg.querySelector('button[aria-pressed="true"]');
        setPeriod(on ? on.dataset.period : null);
      }).observe(periodSeg, { subtree: true, attributes: true, attributeFilter: ["aria-pressed"] });
    }
    const fetchBtn = document.getElementById("disco-fetchBtn");
    if (fetchBtn) {
      new MutationObserver(() => setFetching(fetchBtn.disabled))
        .observe(fetchBtn, { attributes: true, attributeFilter: ["disabled"] });
    }
  }, []);

  const changeTab = (v) => {
    if (!v) return;
    setTab(v);
    if (window.__ml) window.__ml.showTab(v);
  };

  const changePeriod = (v) => {
    if (!v) return;
    setPeriod(v);
    clickLegacy(`#periodSeg button[data-period="${v}"]`);
  };

  const changeDiscoSeg = (v) => {
    if (!v) return;
    setDiscoSeg(v);
    clickLegacy(`#discoSeg button[data-tab="${v}"]`);
  };

  const changeMerge = (checked) => {
    setMerge(checked);
    const el = document.getElementById("disco-mergeToggle");
    if (el && el.checked !== checked) {
      el.checked = checked;
      el.dispatchEvent(new Event("change", { bubbles: true }));
    }
  };

  const changeSearch = (v) => {
    setSearch(v);
    const el = document.getElementById("artistSearch");
    if (el) {
      el.value = v;
      el.dispatchEvent(new Event("input", { bubbles: true }));
    }
  };

  // 本文DOMはlegacy.jsが所有する。再描画でinnerHTMLが差し替わらないよう固定する。
  const content = useMemo(
    () => <div className="content" dangerouslySetInnerHTML={{ __html: MARKUP }} />, []);

  return (
    <div className="app">
      {content}

      {mounts["glisse-period"] && createPortal(
        <SegmentedControl
          aria-label="期間"
          size="lg"
          value={period}
          onValueChange={changePeriod}
          items={[
            { value: "all", label: "全期間" },
            { value: "year", label: "直近1年" },
            { value: "half", label: "直近6か月" },
            { value: "month", label: "直近30日" }
          ]}
        />, mounts["glisse-period"])}

      {mounts["glisse-search"] && createPortal(
        <Input
          type="search"
          size="lg"
          placeholder="アーティスト名で絞り込む"
          aria-label="アーティスト名で絞り込む"
          autoComplete="off"
          value={search}
          onValueChange={changeSearch}
        />, mounts["glisse-search"])}

      {mounts["glisse-disco-seg"] && createPortal(
        <SegmentedControl
          aria-label="表示切替"
          size="lg"
          value={discoSeg}
          onValueChange={changeDiscoSeg}
          items={[
            { value: "unheard", label: "未聴" },
            { value: "heard", label: "聴いた" },
            { value: "albums", label: "アルバム別" }
          ]}
        />, mounts["glisse-disco-seg"])}

      {mounts["glisse-merge"] && createPortal(
        <span className="merge-row" onClick={() => changeMerge(!merge)}>
          <Switch checked={merge} onCheckedChange={changeMerge}
            aria-label="バージョン違いを同一曲とみなす" />
          <span>バージョン違い（Live / Remaster / Acoustic等）を同一曲とみなす</span>
        </span>, mounts["glisse-merge"])}

      {mounts["glisse-disco-fetchBtn"] && createPortal(
        <Button variant="filled" size="lg" tint="#c73e1d" disabled={fetching}
          onClick={() => clickLegacy("#disco-fetchBtn")}>カタログを取得</Button>,
        mounts["glisse-disco-fetchBtn"])}

      {mounts["glisse-pickBtn"] && createPortal(
        <Button variant="filled" size="lg" tint="#c73e1d"
          onClick={() => clickLegacy("#pickBtn")}>ファイルを選ぶ</Button>,
        mounts["glisse-pickBtn"])}

      {mounts["glisse-cardBtn"] && createPortal(
        <Button variant="filled" size="lg" tint="#c73e1d"
          onClick={() => clickLegacy("#cardBtn")}>カード画像を作る</Button>,
        mounts["glisse-cardBtn"])}

      <div className="tabbar-wrap">
        <TabBar aria-label="タブ" value={tab} onValueChange={changeTab} items={TABS} />
      </div>
    </div>
  );
}
