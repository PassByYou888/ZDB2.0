object StockForm: TStockForm
  Left = 0
  Top = 0
  Caption = #36827#38144#23384#65306#36827#36135#12289#20986#36135#12289#32467#23384#19982#27611#21033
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
      Caption = #36827#38144#23384#65306#19968#24352#21333#25913#20004#21015#65292#22235#20010#21830#21697#19968#26412#36134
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
      Caption = #36135#21334#24471#23545#19981#23545#65292#19981#30475#30028#38754#65292#30475#19977#20010#25968#65306#32467#23384#25968#37327#12289#32467#23384#37329#39069#12289#32467#36716#25104#26412#33021#19981#33021#20114#30456#38500#24471#36890#12290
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
      Caption = #25353#30495#23454#38376#24215#30340#36208#27861#65306#26399#21021#32#8594#32#37319#36141#20837#24211#32#8594#32#38144#21806#20986#24211#65288#21547#19968#24352#25972#21333#36864#22238#65289#8594#32#32467#23384#32#8594#32#27611#21033#19982#23545#36134#12290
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
    object btnBuild: TButton
      Left = 12
      Top = 10
      Width = 190
      Height = 36
      Caption = #9312#32#24314#36134#19982#26399#21021
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Build
    end
    object btnIn: TButton
      Left = 212
      Top = 10
      Width = 190
      Height = 36
      Caption = #9313#32#37319#36141#20837#24211
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_In
    end
    object btnOut: TButton
      Left = 412
      Top = 10
      Width = 190
      Height = 36
      Caption = #9314#32#38144#21806#20986#24211
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Out
    end
    object btnStock: TButton
      Left = 612
      Top = 10
      Width = 190
      Height = 36
      Caption = #9315#32#32467#23384#19982#25104#26412
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Stock
    end
    object btnMargin: TButton
      Left = 812
      Top = 10
      Width = 190
      Height = 36
      Caption = #9316#32#27611#21033#19982#23545#36134
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Margin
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
      Caption = #36827#38144#23384#65306#20808#30475#36135#65292#20877#30475#38065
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
      Caption = #28857#12300#9312#32#24314#36134#19982#26399#21021#12301#24320#22987#12290#20116#39029#36208#23436#65292#36134#33021#23545#19978#12290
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