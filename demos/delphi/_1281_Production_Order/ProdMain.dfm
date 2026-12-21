object ProdForm: TProdForm
  Left = 0
  Top = 0
  Caption = #29983#20135#65306#24037#21333#12289#39046#26009#12289#25253#24037#19982#23436#24037
  ClientHeight = 740
  ClientWidth = 1280
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Constraints.MinHeight = 779
  Constraints.MinWidth = 1296
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnResize = FormResize
  PixelsPerInch = 96
  TextHeight = 21
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1280
    Height = 118
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 10
      Width = 900
      Height = 34
      Caption = #29983#20135#65306#20808#25286#26009#65292#20877#24320#24037#65292#26368#21518#25353#33391#21697#20837#24211
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 16
      Top = 48
      Width = 1220
      Height = 24
      Caption = #24037#21333#19981#26159#19968#24352#32440#65292#26159#34#35201#20160#20040#26009#12289#35201#22810#23569#12289#39046#20102#22810#23569#12289#25253#20102#22810#23569#34#22235#20214#20107#21516#26102#23545#24471#19978#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 16
      Top = 82
      Width = 1220
      Height = 22
      Caption = #9312#32#66#79#77#32#20004#23618#23637#24320#65288#27599#20010#26009#21495#32#43#50#37#32#21521#19978#21462#25972#65289#9313#32#19979#36798#19977#24352#24037#21333#32#9314#32#39046#26009#65288#21547#19968#24352#36229#39046#36864#22238#65289#9315#32#25253#24037#32#9316#32#23436#24037#19982#29289#26009#27719#24635#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 118
    Width = 1280
    Height = 58
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 1
    object btnBom: TButton
      Left = 12
      Top = 10
      Width = 190
      Height = 36
      Caption = #9312#32#66#79#77#32#19982#23637#24320
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Bom
    end
    object btnWo: TButton
      Left = 212
      Top = 10
      Width = 190
      Height = 36
      Caption = #9313#32#19979#36798#24037#21333
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Wo
    end
    object btnIssue: TButton
      Left = 412
      Top = 10
      Width = 190
      Height = 36
      Caption = #9314#32#39046#26009
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Issue
    end
    object btnReport: TButton
      Left = 612
      Top = 10
      Width = 190
      Height = 36
      Caption = #9315#32#25253#24037
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Report
    end
    object btnDone: TButton
      Left = 812
      Top = 10
      Width = 190
      Height = 36
      Caption = #9316#32#23436#24037#19982#27719#24635
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Done
    end
  end
  object pnlCard: TPanel
    Left = 940
    Top = 176
    Width = 340
    Height = 540
    Align = alRight
    BevelOuter = bvNone
    Color = 15333352
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 20
      Top = 18
      Width = 300
      Height = 62
      Caption = #29983#20135#65306#20808#25286#26009#65292#20877#24320#24037
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4226880
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      WordWrap = True
    end
    object lblSub: TLabel
      Left = 20
      Top = 86
      Width = 300
      Height = 56
      Caption = #28857#12300#9312#32#66#79#77#32#19982#23637#24320#12301#24320#22987#12290#20116#39029#36208#23436#65292#24037#21333#33021#23436#24037#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGrayText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object mmoDetail: TMemo
      Left = 16
      Top = 150
      Width = 288
      Height = 370
      BorderStyle = bsNone
      Color = 15333352
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      Lines.Strings = (
        '')
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      WordWrap = True
      TabOrder = 0
    end
  end
  object sgCells: TStringGrid
    Left = 0
    Top = 176
    Width = 940
    Height = 540
    Align = alClient
    ColCount = 6
    ColWidths = (
      120
      230
      150
      130
      110
      200)
    DefaultRowHeight = 26
    FixedCols = 0
    RowCount = 2
    FixedRows = 1
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect]
    TabOrder = 3
    OnSelectCell = Grid_Select
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 712
    Width = 1280
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
end