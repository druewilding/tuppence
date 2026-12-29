# klods' form builder, whose required: only marks the label. This makes the browser insist on the field too.
class ApplicationFormBuilder < Klods::FormBuilder
  def klods_field(method, required: false, **options)
    super(method, :required => required, "required" => required, **options)
  end

  def klods_select(method, choices = [], required: false, **options)
    super(method, choices, :required => required, "required" => required, **options)
  end
end
