object PriceForm: TPriceForm
  Left = 0
  Top = 0
  Caption = #25209#37327#25913#20215#65306#20840#23545#25165#29983#25928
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
      Width = 300
      Height = 34
      Caption = #25209#37327#25913#20215#65306#20840#23545#25165#29983#25928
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
      Caption = #22235#21313#34892#25913#20215#37324#28151#36827#19977#34892#33039#25968#25454#65306#36305#19968#21322#20572#19979#65292#35841#20063#35828#19981#28165#21738#20123#20215#25913#20102#12289#21738#20123#27809#25913#12290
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
      Caption = #24590#20040#29992#65306#9312' '#20934#22791#21830#21697#19982#28165#21333#12288#9313' '#25972#25209#25552#20132#65288#36935#21040#22351#34892#25972#20307#22238#28378#65289#12288#9314' '#36339#36807#22351#34892#25552#20132#65288#22909#30340#20808#29983#25928#65289#12290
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
    object btnSeed: TButton
      Left = 24
      Top = 10
      Width = 180
      Height = 38
      Caption = #9312' '#20934#22791#21830#21697#19982#28165#21333
      TabOrder = 0
      OnClick = On_Seed
    end
    object btnStrict: TButton
      Left = 216
      Top = 10
      Width = 196
      Height = 38
      Caption = #9313' '#25972#25209#25552#20132#65288#20840#23545#25165#29983#25928#65289
      TabOrder = 1
      OnClick = On_Strict
    end
    object btnLoose: TButton
      Left = 424
      Top = 10
      Width = 190
      Height = 38
      Caption = #9314' '#36339#36807#22351#34892#25552#20132
      Default = True
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 2
      OnClick = On_Loose
    end
    object lblHint: TLabel
      Anchors = [akTop, akRight]
      Left = 628
      Top = 18
      Width = 380
      Height = 22
      AutoSize = False
      Caption = #19968#20010#20107#21153#21253#20303#25972#25209#65306#22351#34892#19968#20986#29616#65292#21069#38754#20889#30340#20840#37096#25764#38144#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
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
    Left = 660
    Top = 184
    Width = 360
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
      Width = 324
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
      ExplicitWidth = 300
    end
    object lblSub: TLabel
      Left = 18
      Top = 96
      Width = 324
      Height = 72
      Align = alTop
      AutoSize = False
      Caption = #28857#12300#9312' '#20934#22791#21830#21697#19982#25913#20215#28165#21333#12301#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
      ExplicitWidth = 300
    end
    object mmoDetail: TMemo
      Left = 18
      Top = 178
      Width = 324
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
    ColCount = 6
    ColWidths = (
      52
      96
      150
      84
      84
      150)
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
      Caption = #36824#27809#26377#21830#21697#65292#28857#12300#9312' '#20934#22791#21830#21697#19982#25913#20215#28165#21333#12301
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
