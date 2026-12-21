object PagingForm: TPagingForm
  Left = 0
  Top = 0
  Caption = #21313#19975#34892#21488#36134#65306#32763#39029#19981#32763#36710
  ClientHeight = 720
  ClientWidth = 1020
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Constraints.MinHeight = 759
  Constraints.MinWidth = 1036
  Position = poScreenCenter
  OnCreate = FormCreate
  OnClose = FormClose
  OnResize = FormResize
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 122
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 24
      Top = 14
      Width = 360
      Height = 34
      Caption = #21313#19975#34892#21488#36134#65306#32763#39029#19981#32763#36710
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 24
      Top = 58
      Width = 960
      Height = 24
      AutoSize = False
      Caption = #21313#19975#34892#30340#34920#25346#21040#34920#26684#25511#20214#19978#65292#19968#28378#21160#23601#21345#65306#35201#20040#27599#27425#20174#22836#25968#34892#65292#35201#20040#25226#25972#24352#34920#22622#36827#20869#23384#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 24
      Top = 88
      Width = 960
      Height = 22
      AutoSize = False
      Caption = #24590#20040#29992#65306#9312' '#29983#25104#21313#19975#34892#12288#9313' '#30452#25509#36339#21040#26411#39029#65288#30475#32791#26102#65289#12288#9314' '#39034#24207#32763#20116#39029#12288#9315' '#20877#25343#12300#27599#39029#19968#34892#12301#30340#31383#21475#23545#29031#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clNavy
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 122
    Width = 1020
    Height = 62
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 1
    object btnBuild: TButton
      Left = 24
      Top = 10
      Width = 180
      Height = 38
      Caption = #9312' '#29983#25104' 10 '#19975#34892
      TabOrder = 0
      OnClick = On_Build
    end
    object btnJump: TButton
      Left = 216
      Top = 10
      Width = 150
      Height = 38
      Caption = #9313' '#36339#21040#26411#39029
      Default = True
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 1
      OnClick = On_Jump
    end
    object btnWalk: TButton
      Left = 378
      Top = 10
      Width = 160
      Height = 38
      Caption = #9314' '#39034#24207#32763' 5 '#39029
      TabOrder = 2
      OnClick = On_Walk
    end
    object btnNarrow: TButton
      Left = 550
      Top = 10
      Width = 170
      Height = 38
      Caption = #9315' '#27599#39029#19968#34892#23545#29031
      TabOrder = 3
      OnClick = On_Narrow
    end
    object lblHint: TLabel
      Anchors = [akTop, akRight]
      Left = 736
      Top = 4
      Width = 280
      Height = 30
      AutoSize = False
      Caption = #39029#22823#23567' 50 '#34892#65307#31383#21475#19968#23567#23601#36880#34892#35835#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 692
    Width = 1020
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
  object pnlCard: TPanel
    Left = 620
    Top = 184
    Width = 400
    Height = 517
    Align = alRight
    AlignWithMargins = True
    BevelOuter = bvNone
    Color = 15328744
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 18
      Top = 18
      Width = 364
      Height = 66
      Align = alTop
      Alignment = taLeftJustify
      AutoSize = False
      Caption = #31561#24453#25805#20316
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210688
      Font.Height = -24
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
      WordWrap = True
    end
    object lblSub: TLabel
      Left = 18
      Top = 96
      Width = 364
      Height = 72
      Align = alTop
      AutoSize = False
      Caption = #28857#12300#9312' '#29983#25104' 10 '#19975#34892#12301#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object mmoDetail: TMemo
      Left = 18
      Top = 178
      Width = 364
      Height = 321
      Align = alClient
      AlignWithMargins = True
      BorderStyle = bsNone
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210752
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 0
    end
  end
  object sgRows: TStringGrid
    Left = 12
    Top = 196
    Width = 636
    Height = 505
    Align = alClient
    AlignWithMargins = True
    ColCount = 5
    ColWidths = (
      76
      190
      92
      112
      124)
    DefaultRowHeight = 24
    FixedCols = 0
    RowCount = 2
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -16
    Font.Name = 'Microsoft YaHei UI'
    Font.Style = []
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goColSizing, goRangeSelect, goRowSelect]
    ParentFont = False
    TabOrder = 3
  end
  object pnlEmpty: TPanel
    Left = 24
    Top = 208
    Width = 612
    Height = 481
    Align = alClient
    AlignWithMargins = True
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 4
    object lblEmpty: TLabel
      Left = 0
      Top = 0
      Width = 612
      Height = 481
      Align = alClient
      Alignment = taCenter
      AutoSize = False
      Caption = #36824#27809#26377#25968#25454#65292#28857#12300#9312' '#29983#25104' 10 '#19975#34892#12301
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
      WordWrap = True
    end
  end
end
