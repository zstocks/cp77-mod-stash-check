// StashCheck, step 6: badge item tiles whose item already has a copy in the stash.
//
// Rules (ROADMAP.md, Goal):
//   Weapons:  the stash holds the same record (one record = one preset/skin)
//             at Tier 5++ (Legendary, plus >= 2). The backpack copy's own tier
//             does not matter.
//   Clothing: the stash holds the same record.
// The badge only shows on the player's own tiles (backpack, and the player
// side of the vendor and stash screens), never on vendor stock or on the
// stash's own contents.
//
// Patterns copied from mods running on this install:
//   Virtual Atelier  r6\scripts\virtual-atelier-full\virtual-store\StateIndicators.reds
//   EquipmentEx      r6\scripts\EquipmentEx\EquipmentEx.reds (ScriptableSystem + GetInstance)
//   DisclosedHiddenGems r6\scripts\DisclosedHiddenGems\Annotations\PlayerPuppet.reds (stash entity hash)
// Vanilla classes verified in reference\cyberpunk\UI\inventory\inventoryItemDisplayController.script
// and reference\cyberpunk\UI\inventory\InventoryItem.script.

module StashCheck

// ---------------------------------------------------------------------------
// Stash lookup, cached for one second of engine time (engine time keeps
// running while menus are open, game time does not).
// ---------------------------------------------------------------------------

public class StashCheckSystem extends ScriptableSystem {
  private let m_stash: wref<Stash>;                 // captured when the stash entity attaches (see below)
  private let m_weaponRecords: array<TweakDBID>;    // records with a Legendary++ copy in the stash
  private let m_clothingRecords: array<TweakDBID>;  // records with any copy in the stash
  private let m_builtAt: Float;
  private let m_valid: Bool;

  public static func GetInstance(game: GameInstance) -> ref<StashCheckSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(NameOf<StashCheckSystem>()) as StashCheckSystem;
  }

  // Called from two places: the CET half (init.lua) finds the persistent
  // stash entity by its fixed hash from anywhere in the world and registers
  // it; the OnTakeControl wrap below registers an apartment stash device when
  // it streams in. First registration wins; a streamed-out device nulls the
  // weak ref and the next CET tick re-registers the persistent entity.
  public func RegisterStash(stash: ref<Stash>) -> Void {
    if IsDefined(this.m_stash) || !IsDefined(stash) {
      return;
    }
    this.m_stash = stash;
    this.m_valid = false;
  }

  public func HasStash() -> Bool {
    return IsDefined(this.m_stash);
  }

  // True when `itemID` (an item the player holds) already has a qualifying
  // copy in the stash.
  public func IsCovered(itemID: ItemID) -> Bool {
    this.RefreshIfStale();
    if !this.m_valid {
      return false;
    }
    let record: TweakDBID = ItemID.GetTDBID(itemID);
    if RPGManager.IsItemWeapon(itemID) {
      return ArrayContains(this.m_weaponRecords, record);
    }
    if RPGManager.IsItemClothing(itemID) {
      return ArrayContains(this.m_clothingRecords, record);
    }
    return false;
  }

  private func RefreshIfStale() -> Void {
    let now: Float = EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance()));
    if this.m_valid && now - this.m_builtAt < 1.0 {
      return;
    }
    this.Rebuild(now);
  }

  private func Rebuild(now: Float) -> Void {
    let game: GameInstance = this.GetGameInstance();
    ArrayClear(this.m_weaponRecords);
    ArrayClear(this.m_clothingRecords);
    this.m_builtAt = now;
    this.m_valid = false;

    // One persistent stash entity is shared by every stash in the game and
    // stays attached for the whole session (verified in step 2). Building an
    // EntityID from its hash needs Codeware, so instead the entity registers
    // itself when it attaches (OnTakeControl wrap below).
    if !IsDefined(this.m_stash) {
      return;
    }

    let items: array<wref<gameItemData>>;
    if !GameInstance.GetTransactionSystem(game).GetItemList(this.m_stash, items) {
      return;
    }

    for item in items {
      let id: ItemID = item.GetID();
      let record: TweakDBID = ItemID.GetTDBID(id);
      if RPGManager.IsItemClothing(id) {
        if !ArrayContains(this.m_clothingRecords, record) {
          ArrayPush(this.m_clothingRecords, record);
        }
      } else if RPGManager.IsItemWeapon(id) {
        if Equals(RPGManager.GetItemDataQuality(item), gamedataQuality.Legendary)
            && RPGManager.GetItemPlus(item) >= 2.0 {
          if !ArrayContains(this.m_weaponRecords, record) {
            ArrayPush(this.m_weaponRecords, record);
          }
        }
      }
    }
    this.m_valid = true;
  }
}

// The stash entity hands itself to the system when its components resolve.
// OnTakeControl is declared on the vanilla Stash class
// (reference\cyberpunk\devices\stash\stash.script:49).
@wrapMethod(Stash)
protected cb func OnTakeControl(ri: EntityResolveComponentsInterface) -> Bool {
  wrappedMethod(ri);
  StashCheckSystem.GetInstance(this.GetGame()).RegisterStash(this);
}

// ---------------------------------------------------------------------------
// Tile badge
// ---------------------------------------------------------------------------

@addField(InventoryItemDisplayController)
public let stashCheckBadge: wref<inkWidget>;

@wrapMethod(InventoryItemDisplayController)
protected cb func OnInitialize() -> Bool {
  wrappedMethod();
  this.CreateStashCheckBadge();
}

// Legacy refresh path (InventoryItemData): vendor, attachments, some panels.
@wrapMethod(InventoryItemDisplayController)
protected func RefreshUI() -> Void {
  wrappedMethod();
  let show: Bool = false;
  let itemID: ItemID = InventoryItemData.GetID(this.m_itemData);
  if !InventoryItemData.IsEmpty(this.m_itemData) && this.IsStashCheckPlayerContext() {
    show = this.IsStashCheckCovered(itemID);
  }
  this.SetStashCheckBadge(show, itemID);
}

// 2.x refresh path (UIInventoryItem): backpack grid, vendor and stash screens.
// Setup(UIInventoryItem) calls this instead of RefreshUI
// (reference ...inventoryItemDisplayController.script:321-326).
@wrapMethod(InventoryItemDisplayController)
protected func NewRefreshUI(itemData: ref<UIInventoryItem>) -> Void {
  wrappedMethod(itemData);
  let show: Bool = false;
  let itemID: ItemID = ItemID.None();
  if IsDefined(itemData) {
    itemID = itemData.GetID();
    // The item's owner tells the side apart: the player's own items vs the
    // vendor's stock or the stash's contents.
    let owner: wref<GameObject> = itemData.GetOwner();
    if IsDefined(owner) && owner.IsPlayer() {
      show = this.IsStashCheckCovered(itemID);
    }
  }
  this.SetStashCheckBadge(show, itemID);
}

@addMethod(InventoryItemDisplayController)
private final func IsStashCheckPlayerContext() -> Bool {
  return Equals(this.m_itemDisplayContext, ItemDisplayContext.Backpack)
      || Equals(this.m_itemDisplayContext, ItemDisplayContext.VendorPlayer);
}

@addMethod(InventoryItemDisplayController)
private final func IsStashCheckCovered(itemID: ItemID) -> Bool {
  if !ItemID.IsValid(itemID) {
    return false;
  }
  let system: ref<StashCheckSystem> = StashCheckSystem.GetInstance(GetGameInstance());
  return IsDefined(system) && system.IsCovered(itemID);
}

@addMethod(InventoryItemDisplayController)
private final func CreateStashCheckBadge() -> Void {
  // Parent the badge next to the iconic-tint image, which sits in the tile's
  // top layer, above the translucent slot overlay. Appending to the tile root
  // put the badge under that overlay and washed its colour out (Virtual
  // Atelier parents its indicators the same way). Fall back to the root.
  let container: ref<inkCompoundWidget>;
  let tint: ref<inkWidget> = inkWidgetRef.Get(this.m_iconicTint);
  if IsDefined(tint) {
    container = tint.GetParentWidget() as inkCompoundWidget;
  }
  if !IsDefined(container) {
    container = this.GetRootCompoundWidget();
  }
  if !IsDefined(container) {
    return;
  }
  container.RemoveChildByName(n"stashCheckBadge");

  // A neon green check mark inside a circle, drawn from primitives (no
  // vanilla atlas exposes a check icon to scripts, and shipping our own atlas
  // would need an archive). Top right of the tile.
  // The brand yellow (rgb 243,230,0, the rarity-strip yellow), set
  // explicitly: the style sheet's MainColors.Yellow is a pale yellow. Values
  // above 1.0 bloom into a solid disc now that the badge sits above the slot
  // overlay, so keep the channels at or below 1.0.
  let size: Float = 30.0;
  let yellow: HDRColor = new HDRColor(0.95, 0.90, 0.0, 1.0);
  let dark: HDRColor = new HDRColor(0.06, 0.05, 0.02, 1.0);

  let badge: ref<inkCanvas> = new inkCanvas();
  badge.SetName(n"stashCheckBadge");
  badge.SetSize(new Vector2(size, size));
  badge.SetAnchor(inkEAnchor.TopRight);
  badge.SetAnchorPoint(new Vector2(1.0, 0.0));
  badge.SetHAlign(inkEHorizontalAlign.Right);
  badge.SetVAlign(inkEVerticalAlign.Top);
  badge.SetMargin(new inkMargin(0.0, 6.0, 8.0, 0.0));
  badge.SetVisible(false);

  // Ring: a green disc with a smaller dark disc on top.
  let ring: ref<inkCircle> = new inkCircle();
  ring.SetName(n"ring");
  ring.SetSize(new Vector2(size, size));
  ring.SetTintColor(yellow);
  ring.Reparent(badge);

  let inner: ref<inkCircle> = new inkCircle();
  inner.SetName(n"inner");
  inner.SetSize(new Vector2(size - 6.0, size - 6.0));
  inner.SetMargin(new inkMargin(3.0, 3.0, 0.0, 0.0));
  inner.SetTintColor(dark);
  inner.SetOpacity(0.9);
  inner.Reparent(badge);

  // Check mark: two bars rotated about their centers. Positions are the
  // bar's top-left inside the 30x30 canvas before rotation.
  let short: ref<inkRectangle> = new inkRectangle();
  short.SetName(n"checkShort");
  short.SetSize(new Vector2(8.0, 3.5));
  short.SetMargin(new inkMargin(6.5, 15.25, 0.0, 0.0));
  short.SetRenderTransformPivot(new Vector2(0.5, 0.5));
  short.SetRotation(45.0);
  short.SetTintColor(yellow);
  short.Reparent(badge);

  let long: ref<inkRectangle> = new inkRectangle();
  long.SetName(n"checkLong");
  long.SetSize(new Vector2(14.0, 3.5));
  long.SetMargin(new inkMargin(9.5, 12.75, 0.0, 0.0));
  long.SetRenderTransformPivot(new Vector2(0.5, 0.5));
  long.SetRotation(-45.0);
  long.SetTintColor(yellow);
  long.Reparent(badge);

  badge.Reparent(container);
  this.stashCheckBadge = badge;
}

// Weapons: top right (top left holds the rarity bars). Clothing: top left
// (top right holds the mod-slot flag on some pieces).
@addMethod(InventoryItemDisplayController)
private final func SetStashCheckBadge(show: Bool, itemID: ItemID) -> Void {
  if !IsDefined(this.stashCheckBadge) {
    return;
  }
  if show {
    if RPGManager.IsItemClothing(itemID) {
      this.stashCheckBadge.SetAnchor(inkEAnchor.TopLeft);
      this.stashCheckBadge.SetAnchorPoint(new Vector2(0.0, 0.0));
      this.stashCheckBadge.SetHAlign(inkEHorizontalAlign.Left);
      // The parent container starts right of the rarity strip, so a small
      // inset lines up with the clothing-type icon in the bottom left.
      this.stashCheckBadge.SetMargin(new inkMargin(12.0, 6.0, 0.0, 0.0));
    } else {
      this.stashCheckBadge.SetAnchor(inkEAnchor.TopRight);
      this.stashCheckBadge.SetAnchorPoint(new Vector2(1.0, 0.0));
      this.stashCheckBadge.SetHAlign(inkEHorizontalAlign.Right);
      this.stashCheckBadge.SetMargin(new inkMargin(0.0, 6.0, 8.0, 0.0));
    }
  }
  this.stashCheckBadge.SetVisible(show);
}
