object Promo_Form: TPromo_Form
  Left = 0
  Top = 0
  Caption = #20419#38144
  ClientHeight = 680
  ClientWidth = 1180
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1180
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 16
      Width = 60
      Height = 24
      Caption = #20419#38144
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object btnNew: TButton
      Left = 700
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #26032#22686
      TabOrder = 0
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 796
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20445#23384
      TabOrder = 1
      OnClick = btnSaveClick
    end
    object btnDel: TButton
      Left = 892
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #21024#38500
      TabOrder = 2
      OnClick = btnDelClick
    end
    object btnClose: TButton
      Left = 988
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 3
      OnClick = btnCloseClick
    end
  end
  object pnlEdit: TPanel
    Left = 780
    Top = 64
    Width = 400
    Height = 616
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblName: TLabel
      Left = 16
      Top = 12
      Width = 60
      Height = 17
      Caption = #21517#31216
    end
    object lblKind: TLabel
      Left = 16
      Top = 48
      Width = 60
      Height = 17
      Caption = #31867#22411
    end
    object lblTarget: TLabel
      Left = 220
      Top = 48
      Width = 40
      Height = 17
      Caption = #33539#22260
    end
    object lblTargetVal: TLabel
      Left = 16
      Top = 84
      Width = 70
      Height = 17
      Caption = #23545#35937
    end
    object lblValue: TLabel
      Left = 16
      Top = 120
      Width = 60
      Height = 17
      Caption = #25968#20540
    end
    object lblValueHint: TLabel
      Left = 190
      Top = 120
      Width = 190
      Height = 17
      Caption = #19968#20214#21334#36825#20010#20215
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMin: TLabel
      Left = 16
      Top = 156
      Width = 70
      Height = 17
      Caption = #28385#39069
    end
    object lblQtyMin: TLabel
      Left = 210
      Top = 156
      Width = 60
      Height = 17
      Caption = #28385#20214
    end
    object lblFrom: TLabel
      Left = 16
      Top = 192
      Width = 70
      Height = 17
      Caption = #36215#22987#26085
    end
    object lblTo: TLabel
      Left = 200
      Top = 192
      Width = 40
      Height = 17
      Caption = #25130#27490
    end
    object lblHm: TLabel
      Left = 16
      Top = 228
      Width = 70
      Height = 17
      Caption = #36215#22987#26102
    end
    object lblHmTo: TLabel
      Left = 180
      Top = 228
      Width = 40
      Height = 17
      Caption = #25130#27490
    end
    object lblMemo: TLabel
      Left = 16
      Top = 290
      Width = 60
      Height = 17
      Caption = #22791#27880
    end
    object lblStatus: TLabel
      Left = 16
      Top = 322
      Width = 360
      Height = 180
      AutoSize = False
      Caption = #25552#31034
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object edName: TEdit
      Left = 90
      Top = 8
      Width = 290
      Height = 26
      TabOrder = 0
    end
    object cbKind: TComboBox
      Left = 90
      Top = 44
      Width = 110
      Height = 25
      Style = csDropDownList
      TabOrder = 1
      OnChange = cbKindChange
    end
    object cbTarget: TComboBox
      Left = 270
      Top = 44
      Width = 110
      Height = 25
      Style = csDropDownList
      TabOrder = 2
    end
    object edTargetVal: TEdit
      Left = 90
      Top = 80
      Width = 290
      Height = 26
      TabOrder = 3
      TextHint = #21333#21697#22635#21830#21697#32534#30721#65292#21697#31867#22635#20998#31867#21517#65292#20840#22330#30041#31354
    end
    object edValue: TEdit
      Left = 90
      Top = 116
      Width = 90
      Height = 26
      TabOrder = 4
    end
    object edMin: TEdit
      Left = 90
      Top = 152
      Width = 90
      Height = 26
      TabOrder = 5
      Text = '0'
    end
    object edQtyMin: TEdit
      Left = 270
      Top = 152
      Width = 60
      Height = 26
      TabOrder = 6
      Text = '0'
    end
    object edFrom: TEdit
      Left = 90
      Top = 188
      Width = 90
      Height = 26
      TabOrder = 7
      TextHint = '2026-12-01'
    end
    object edTo: TEdit
      Left = 250
      Top = 188
      Width = 90
      Height = 26
      TabOrder = 8
      TextHint = #21487#31354
    end
    object edFromHm: TEdit
      Left = 90
      Top = 224
      Width = 70
      Height = 26
      TabOrder = 9
      TextHint = '18:00'
    end
    object edToHm: TEdit
      Left = 230
      Top = 224
      Width = 70
      Height = 26
      TabOrder = 10
      TextHint = '20:00'
    end
    object cbMemberOnly: TCheckBox
      Left = 90
      Top = 258
      Width = 120
      Height = 21
      Caption = #20165#20250#21592#21487#20139
      TabOrder = 11
    end
    object cbEnabled: TCheckBox
      Left = 230
      Top = 258
      Width = 100
      Height = 21
      Caption = #21551#29992
      Checked = True
      State = cbChecked
      TabOrder = 12
    end
    object edMemo: TEdit
      Left = 90
      Top = 286
      Width = 290
      Height = 26
      TabOrder = 13
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 64
    Width = 780
    Height = 616
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sg: TStringGrid
      Left = 0
      Top = 0
      Width = 780
      Height = 616
      Align = alClient
      ColCount = 9
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSelectCell
      ColWidths = (
        140
        60
        50
        100
        70
        80
        120
        50
        50)
    end
  end
end
