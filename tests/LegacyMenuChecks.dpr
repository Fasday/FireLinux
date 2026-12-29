program LegacyMenuChecks;

uses
  System.StartUpCopy, System.Classes, System.Types, System.UITypes, System.SysUtils,
  FMX.Forms, FMX.Types, FMX.Menus, FMX.Platform, FMX.Platform.Linux,
  FireLinux.Api, FireLinux.Menus, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TLegacyMenuTests = class
  public
    [Test]
    procedure ShortcutsAndHandleLifetime;
  end;

var
  Clicks: Integer;

procedure Click(Data: Pointer); cdecl;
begin
  Assert.IsTrue(Data = @Clicks, 'Original menu callback data');
  Inc(Clicks);
end;

procedure TLegacyMenuTests.ShortcutsAndHandleLifetime;
var
  Service: IFMXMenuService;
begin
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXMenuService, Service), 'Menu service');
  var Form := TForm.CreateNew(nil);
  var Item: Pointer;
  var Info := Default(TFmuxMenuItem);
  try
    Form.Show;
    Pump(120);
    var Root := FmuxCreateMainMenu(FormToWnd(Form));
    var Children := FmuxCreateMenu(FormToWnd(Form));
    Assert.IsTrue((Root <> nil) and (Children <> nil), 'Legacy menu handles');
    Info.Text := 'File';
    Info.Visible := True;
    var Parent := FmuxCreateMenuItem(@Info);
    FmuxMenuAddItem(Root, Parent);
    Info.Text := 'Command';
    Info.ShortCut := Service.TextToShortCut('Ctrl+K');
    Info.Data := @Clicks;
    Info.Click := Click;
    Item := FmuxCreateMenuItem(@Info);
    FmuxMenuAddItem(Children, Item);
    FmuxSetSubmenu(Parent, Children);
    Pump(120);
    Assert.IsTrue(HandleMainMenuKey(Form, Ord('K'), #0, [ssCtrl]), 'Legacy shortcut');
    WaitFor(function: Boolean begin Result := Clicks = 1 end, 'Deferred legacy click');
    Info.Visible := False;
    Assert.IsTrue(FmuxUpdateMenuItem(Item, @Info) = Item, 'Stable item handle');
    HandleMainMenuKey(Form, Ord('K'), #0, [ssCtrl]);
    Pump(150);
    Assert.IsTrue(Clicks = 1, 'Hidden command must not execute');
    Info.Visible := True;
    FmuxUpdateMenuItem(Item, @Info);
    FmuxSetSubmenu(Parent, nil);
    HandleMainMenuKey(Form, Ord('K'), #0, [ssCtrl]);
    Pump(150);
    Assert.IsTrue(Clicks = 1, 'Detached submenu must not execute');
    FmuxSetSubmenu(Parent, Children);
    Assert.IsTrue(HandleMainMenuKey(Form, Ord('K'), #0, [ssCtrl]), 'Reattached submenu');
    WaitFor(function: Boolean begin Result := Clicks = 2 end, 'Reattached command executes');
  finally
    Form.Free;
  end;
  Assert.IsTrue(FmuxUpdateMenuItem(Item, @Info) = nil, 'Freed item handle rejected');
end;

begin
  StartChecks;
  RunFixture(TLegacyMenuTests);
end.
