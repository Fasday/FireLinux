program DBusChecks;

uses
  System.SysUtils, FireLinux.DBus,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TDBusTests = class
  public
    [Test]
    procedure FileChooserVersion;
  end;

procedure TDBusTests.FileChooserVersion;
var
  Bus: TDBusConnection;
  Reply: TDBusMessage;
  Intf, Prop: TDBusValue;
begin
  Bus := TDBusConnection.Create;
  try
    System.Writeln('D-Bus connected: ' + Bus.UniqueName);
    Intf := TDBusValue.Str('org.freedesktop.portal.FileChooser');
    Prop := TDBusValue.Str('version');
    try
      Reply := Bus.Call('org.freedesktop.portal.Desktop', '/org/freedesktop/portal/desktop',
        'org.freedesktop.DBus.Properties', 'Get', [Intf, Prop]);
      try
        Assert.IsTrue(Reply.Body[0].Children[0].Number = 4, 'FileChooser version');
      finally
        Reply.Free;
      end;
    finally
      Intf.Free;
      Prop.Free;
    end;
  finally
    Bus.Free;
  end;
end;

begin
  RunFixture(TDBusTests);
end.
